/// Android で、アプリを閉じても散歩の記録を続けるための裏の処理(ADR 0018)。
///
/// flutter_foreground_task のフォアグラウンドサービスの中で、画面とは別の Flutter エンジン
/// (裏の処理)を動かし、そこで測位して点を DB に保存する([RecordingTaskHandler])。
/// 画面のエンジンが消えても(アプリを閉じる・OS に終了させられる)サービスは残り、
/// 記録を続ける。常に記録するので(ADR 0026)、通知に「記録を終える」ボタンは出さず、
/// 通知は重要度を最小にして目立たなくする(Android 13 以降は通知を横にスワイプして消せ、
/// 消しても記録は続く)。日が変わると、裏の処理の中で新しい軌跡に切り替える。
///
/// 画面側は [ForegroundTaskRecordingService] 越しに開始・終了し、保存した点の数などを受け取る。
/// 記録中の軌跡の ID はサービスのデータ(SharedPreferences)に保存し、アプリを開き直したときや、
/// OS がサービスを作り直したときに続きから記録できるようにする。
/// 位置情報がオフになるなどして測位が止まっても、サービスは止めずに測位をやり直す(ADR 0039)。
/// 最後に止まった時刻と理由は、サービスのデータ([lastInterruptionKey])に残す。
///
/// 前提:
/// - AndroidManifest.xml に flutter_foreground_task の ForegroundService を
///   `foregroundServiceType="location"` で宣言している
/// - main() で FlutterForegroundTask.initCommunicationPort() を呼んでいる
/// - 記録は画面を開いているときに始める(Android 14 以降、位置情報のサービスは画面が
///   見えているときにしか始められない)。端末の再起動・アプリの更新のあとは、位置情報が
///   「常に許可」なら裏から起動し直す(background_location.dart、ADR 0026)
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

/// サービスのデータに保存する、最後に測位が止まった時刻(ISO 8601)と理由のキー。
/// 「2026-12-11T21:48:00.000 測位でエラーが出ました(...)」の形。後から原因を調べるため。
const lastInterruptionKey = 'lastRecordingInterruption';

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
        // チャンネルの重要度は一度作ると変えられないので、手動で始めていたころの
        // 'walk_recording' とは別のチャンネルにする
        channelId: 'walk_recording_always',
        channelName: '散歩の記録(常時)',
        channelDescription: '常に記録している間に表示します。音・振動は出しません',
        // 状態バーにアイコンを出さず、通知の一覧でも折りたたんで下の方に出す
        channelImportance: NotificationChannelImportance.MIN,
        priority: NotificationPriority.MIN,
        visibility: NotificationVisibility.VISIBILITY_SECRET,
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
        // 端末の再起動・アプリの更新のあとも、裏から起動し直して続きから記録する。
        // 位置情報が「常に許可」でないと Android に起動を断られ、次にアプリを開いたときに始まる
        autoRunOnBoot: true,
        autoRunOnMyPackageReplaced: true,
      ),
    );

    await FlutterForegroundTask.saveData(key: _trackIdKey, value: trackId);
    var result = await FlutterForegroundTask.startService(
      serviceId: _serviceId,
      serviceTypes: const [ForegroundServiceTypes.location],
      notificationTitle: 'sanpo+ で記録しています',
      notificationText: '歩いた道を残しています',
      notificationInitialRoute: '/',
      callback: startRecordingCallback,
    );
    if (result case ServiceRequestFailure(
      error: ServiceAlreadyStartedException(),
    )) {
      // サービスはもう動いているのに、記録中の軌跡の ID を見失っている。アプリの更新の
      // 直後にアプリを開くと、裏からの起動と画面からの開始が重なってこうなる。
      // 裏の処理を作り直し、いま保存した ID の軌跡に記録させる(サービスは止めない)
      result = await FlutterForegroundTask.restartService();
    }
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
      case 'trackChanged':
        _events.add(
          RecordingTrackChanged(
            trackId,
            data['newTrackId'] as String,
            DateTime.fromMillisecondsSinceEpoch(data['startedAt'] as int),
          ),
        );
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
    final track = await repository.fetchTrack(trackId);
    _session = RecordingSession(
      repository: repository,
      // このエンジンはすでにフォアグラウンドサービスの中なので、geolocator の通知は出さない
      source: const GeolocatorPositionSource(inForegroundService: true),
      trackId: trackId,
      startedAt: track?.startedAt,
      initialCount: existing,
      // 点ごとに通知を書き換えると電池を使うので、通知は始めたときのまま変えない
      onPointSaved: (count) {
        FlutterForegroundTask.sendDataToMain({
          'type': 'points',
          'trackId': _trackId,
          'count': count,
        });
      },
      onInterrupted: (reason) {
        unawaited(
          FlutterForegroundTask.saveData(
            key: lastInterruptionKey,
            value: '${DateTime.now().toIso8601String()} $reason',
          ),
        );
      },
      onFailed: (reason) {
        FlutterForegroundTask.sendDataToMain({
          'type': 'failed',
          'trackId': _trackId,
          'reason': reason,
        });
        unawaited(_finishAndStop());
      },
      onTrackChanged: (previous, next, startedAt) {
        _trackId = next;
        // OS に作り直されたときに、新しい軌跡の続きから記録するため
        unawaited(
          FlutterForegroundTask.saveData(key: _trackIdKey, value: next),
        );
        FlutterForegroundTask.sendDataToMain({
          'type': 'trackChanged',
          'trackId': previous,
          'newTrackId': next,
          'startedAt': startedAt.millisecondsSinceEpoch,
        });
      },
    )..start();
  }

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  void onNotificationPressed() => FlutterForegroundTask.launchApp('/');

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    await _closeTrack();
    await _db?.close();
    _db = null;
  }

  /// 記録を終えてサービスを止める(失敗したとき)。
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
