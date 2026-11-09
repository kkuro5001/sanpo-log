/// Android で、アプリを閉じても散歩の記録を続けるための裏の処理(ADR 0018)。
///
/// flutter_foreground_task のフォアグラウンドサービスの中で、画面とは別の Flutter エンジン
/// (裏の処理)を動かし、そこで測位して点を DB に保存する([RecordingTaskHandler])。
/// 画面のエンジンが消えても(アプリを閉じる・OS に終了させられる)サービスは残り、
/// 「記録を終える」(アプリの画面か、通知のボタン)まで記録を続ける。
///
/// 画面側は [ForegroundTaskRecordingService] 越しに開始・終了し、保存した点の数などを受け取る。
/// 記録中の軌跡の ID はサービスのデータ(SharedPreferences)に保存し、アプリを開き直したときや、
/// OS がサービスを作り直したときに続きから記録できるようにする。
///
/// 前提:
/// - AndroidManifest.xml に flutter_foreground_task の ForegroundService を
///   `foregroundServiceType="location"` で宣言している
/// - main() で FlutterForegroundTask.initCommunicationPort() を呼んでいる
/// - 記録は画面を開いているときに始める(Android 14 以降、位置情報のサービスは画面が
///   見えているときにしか始められない。「常に許可」の権限は使わない)
library;

import 'dart:async';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';

import '../../core/database/app_database.dart';
import 'position_source.dart';
import 'recording_service.dart';
import 'recording_session.dart';
import 'track_repository.dart';

/// サービスのデータに保存する、記録中の軌跡の ID のキー。
const _trackIdKey = 'recordingTrackId';

/// 通知の「記録を終える」ボタンの ID。
const _stopButtonId = 'stop';

const _serviceId = 1001;

/// 裏の処理(サービスのエンジン)の入口。トップレベル関数でないと呼べない。
@pragma('vm:entry-point')
void startRecordingCallback() {
  FlutterForegroundTask.setTaskHandler(RecordingTaskHandler());
}

/// 画面側から、フォアグラウンドサービスでの記録を操作する。
class ForegroundTaskRecordingService implements RecordingService {
  ForegroundTaskRecordingService() {
    FlutterForegroundTask.addTaskDataCallback(_onData);
  }

  final _events = StreamController<RecordingEvent>.broadcast();

  @override
  Stream<RecordingEvent> get events => _events.stream;

  @override
  Future<String?> runningTrackId() async {
    if (!await FlutterForegroundTask.isRunningService) return null;
    return FlutterForegroundTask.getData<String>(key: _trackIdKey);
  }

  @override
  Future<String?> start(String trackId) async {
    // Android 13 以降は、記録中の通知を出すのに通知の権限が要る。
    // 拒否されても記録は続く(通知が見えないだけ)。
    if (await FlutterForegroundTask.checkNotificationPermission() !=
        NotificationPermission.granted) {
      await FlutterForegroundTask.requestNotificationPermission();
    }

    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'walk_recording',
        channelName: '散歩の記録',
        channelDescription: '散歩を記録している間に表示します',
        onlyAlertOnce: true,
      ),
      iosNotificationOptions: const IOSNotificationOptions(
        showNotification: false,
      ),
      foregroundTaskOptions: ForegroundTaskOptions(
        // 測位はストリームで受けるので、決まった間隔の呼び出しは使わない
        eventAction: ForegroundTaskEventAction.nothing(),
        // 画面を消している間に端末が眠り、点がまとめて届くのを防ぐ
        allowWakeLock: true,
        // OS にサービスを止められたら作り直してもらい、続きから記録する
        allowAutoRestart: true,
        // アプリを閉じても(最近使ったアプリから消しても)記録を続ける
        stopWithTask: false,
      ),
    );

    await FlutterForegroundTask.saveData(key: _trackIdKey, value: trackId);
    final result = await FlutterForegroundTask.startService(
      serviceId: _serviceId,
      serviceTypes: const [ForegroundServiceTypes.location],
      notificationTitle: 'sanpo+ で散歩を記録しています',
      notificationText: 'アプリを閉じても記録を続けます',
      notificationButtons: const [
        NotificationButton(id: _stopButtonId, text: '記録を終える'),
      ],
      notificationInitialRoute: '/',
      callback: startRecordingCallback,
    );
    if (result case ServiceRequestFailure(:final error)) {
      await FlutterForegroundTask.removeData(key: _trackIdKey);
      return '記録を始められませんでした($error)';
    }
    return null;
  }

  @override
  Future<void> stop() async {
    // サービスを止めると、裏の処理の onDestroy が書き込みを終えてから軌跡を閉じる
    await FlutterForegroundTask.stopService();
    await FlutterForegroundTask.removeData(key: _trackIdKey);
  }

  void _onData(Object data) {
    if (data is! Map) return;
    final trackId = data['trackId'];
    if (trackId is! String) return;
    switch (data['type']) {
      case 'points':
        _events.add(RecordingPointsSaved(trackId, data['count'] as int));
      case 'failed':
        _events.add(RecordingFailed(trackId, data['reason'] as String));
      case 'stopped':
        _events.add(RecordingStoppedOutside(trackId));
    }
  }

  @override
  void dispose() {
    FlutterForegroundTask.removeTaskDataCallback(_onData);
    unawaited(_events.close());
  }
}

/// 裏の処理(サービスのエンジン)で動く記録。画面のエンジンとは別に DB に接続する。
class RecordingTaskHandler extends TaskHandler {
  AppDatabase? _db;
  TrackRepository? _repository;
  RecordingSession? _session;
  String? _trackId;

  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    final trackId = await FlutterForegroundTask.getData<String>(
      key: _trackIdKey,
    );
    if (trackId == null) {
      // 記録中の軌跡がない(終えたあとに OS が作り直したなど)。何もせず止める
      await FlutterForegroundTask.stopService();
      return;
    }
    _trackId = trackId;
    final db = _db = AppDatabase();
    final repository = _repository = LocalTrackRepository(db);

    // OS に作り直されたときは、すでにある点の数から数え直す
    final existing = await repository.countPoints(trackId);
    _session = RecordingSession(
      repository: repository,
      // このエンジンはすでにフォアグラウンドサービスの中なので、geolocator の通知は出さない
      source: const GeolocatorPositionSource(inForegroundService: true),
      trackId: trackId,
      initialCount: existing,
      onPointSaved: (count) {
        FlutterForegroundTask.sendDataToMain({
          'type': 'points',
          'trackId': trackId,
          'count': count,
        });
        FlutterForegroundTask.updateService(
          notificationTitle: 'sanpo+ で散歩を記録しています',
          notificationText: '$count 点を記録しました',
        );
      },
      onFailed: (reason) {
        FlutterForegroundTask.sendDataToMain({
          'type': 'failed',
          'trackId': trackId,
          'reason': reason,
        });
        unawaited(_finishAndStop());
      },
    )..start();
  }

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  void onNotificationButtonPressed(String id) {
    if (id != _stopButtonId) return;
    final trackId = _trackId;
    if (trackId != null) {
      FlutterForegroundTask.sendDataToMain({
        'type': 'stopped',
        'trackId': trackId,
      });
    }
    unawaited(_finishAndStop());
  }

  @override
  void onNotificationPressed() => FlutterForegroundTask.launchApp('/');

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    await _closeTrack();
    await _db?.close();
    _db = null;
  }

  /// 記録を終えてサービスを止める(通知のボタン・失敗のとき)。
  Future<void> _finishAndStop() async {
    await _closeTrack();
    await FlutterForegroundTask.removeData(key: _trackIdKey);
    await FlutterForegroundTask.stopService();
  }

  /// 測位をやめ、書き込みが終わってから軌跡を閉じる。何度呼んでもよい。
  Future<void> _closeTrack() async {
    final session = _session;
    _session = null;
    await session?.stop();
    final trackId = _trackId;
    if (trackId != null) {
      // すでに画面側で閉じていれば何もしない(finishTrack は終えていない軌跡だけを閉じる)
      await _repository?.finishTrack(trackId, DateTime.now());
    }
  }
}
