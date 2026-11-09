/// 散歩の記録を始める・終える処理と、記録中かどうかの状態(features.md 2-1)。
///
/// 地図画面の「記録を始める」ボタンから [TrackRecorder.start] を呼ぶと、軌跡を作って
/// 記録([RecordingService])を始める。測位と点の保存は RecordingService の側で行い、
/// ここは保存した点の数などを受け取って画面の状態にする。[TrackRecorder.stop] で記録を終え、
/// 軌跡に終了日時を付ける。
///
/// Android では記録をフォアグラウンドサービスの裏の処理で動かすので、アプリを閉じても続く
/// (ADR 0018)。アプリを開き直したら、裏で記録が続いていれば記録中の表示に戻す。
/// 記録の始め方は手動のボタン(ADR 0015)。前回終えられなかった軌跡は、次に記録を始めるときに閉じる。
///
/// 画面からは [trackRecorderProvider] を watch して状態を出し、notifier のメソッドを呼ぶ。
library;

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/app_database.dart';
import 'background_recording.dart';
import 'position_source.dart';
import 'recording_service.dart';
import 'track.dart';
import 'track_repository.dart';

/// 記録の状態。
sealed class TrackRecordingState {
  const TrackRecordingState();
}

/// 記録していない。[error] は直前の開始・記録に失敗した理由(なければ null)。
class TrackRecordingIdle extends TrackRecordingState {
  const TrackRecordingIdle({this.error});
  final String? error;
}

/// 記録を始める準備中(権限の確認・軌跡の作成)。ボタンの二度押しを防ぐために分けている。
class TrackRecordingStarting extends TrackRecordingState {
  const TrackRecordingStarting();
}

/// 記録中。
class TrackRecordingActive extends TrackRecordingState {
  const TrackRecordingActive({
    required this.trackId,
    required this.startedAt,
    this.pointCount = 0,
  });

  final String trackId;
  final DateTime startedAt;

  /// 保存した点の数。
  final int pointCount;

  TrackRecordingActive withPointCount(int count) => TrackRecordingActive(
    trackId: trackId,
    startedAt: startedAt,
    pointCount: count,
  );
}

final trackRepositoryProvider = Provider<TrackRepository>(
  (ref) => LocalTrackRepository(ref.watch(appDatabaseProvider)),
);

final positionSourceProvider = Provider<PositionSource>(
  (ref) => const GeolocatorPositionSource(),
);

/// 記録を動かす場所。Android はフォアグラウンドサービスの裏の処理、それ以外はアプリの中。
final recordingServiceProvider = Provider<RecordingService>((ref) {
  final service = !kIsWeb && Platform.isAndroid
      ? ForegroundTaskRecordingService()
      : InProcessRecordingService(
          repository: () => ref.read(trackRepositoryProvider),
          source: () => ref.read(positionSourceProvider),
        );
  ref.onDispose(service.dispose);
  return service;
});

/// 記録の開始・終了日時に使う時計。テストで時刻を固定するために差し替える。
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

class TrackRecorder extends Notifier<TrackRecordingState> {
  DateTime now() => ref.read(clockProvider)();

  TrackRepository get _repository => ref.read(trackRepositoryProvider);
  RecordingService get _service => ref.read(recordingServiceProvider);

  @override
  TrackRecordingState build() {
    final subscription = _service.events.listen(_onEvent);
    ref.onDispose(subscription.cancel);
    // アプリを開き直したとき、裏で記録が続いていれば記録中の表示に戻す
    Future.microtask(_restore);
    return const TrackRecordingIdle();
  }

  Future<void> _restore() async {
    try {
      final trackId = await _service.runningTrackId();
      if (trackId == null || state is! TrackRecordingIdle) return;
      final track = await _repository.fetchTrack(trackId);
      if (track == null || track.isFinished || state is! TrackRecordingIdle) {
        return;
      }
      state = TrackRecordingActive(
        trackId: trackId,
        startedAt: track.startedAt,
        pointCount: await _repository.countPoints(trackId),
      );
    } on Exception {
      // 戻せなくても、記録していない表示のままにする(裏の記録は続いている)
    }
  }

  void _onEvent(RecordingEvent event) {
    final current = state;
    if (current is! TrackRecordingActive || current.trackId != event.trackId) {
      return;
    }
    switch (event) {
      case RecordingPointsSaved(:final count):
        state = current.withPointCount(count);
      case RecordingFailed(:final reason):
        unawaited(_finish(error: reason));
      case RecordingStoppedOutside():
        state = const TrackRecordingIdle();
    }
  }

  /// 記録を始める。記録中・準備中なら何もしない。
  Future<void> start() async {
    if (state is! TrackRecordingIdle) return;
    state = const TrackRecordingStarting();

    final String trackId;
    final DateTime startedAt;
    try {
      final reason = await ref.read(positionSourceProvider).ensureAvailable();
      if (reason != null) {
        state = TrackRecordingIdle(error: reason);
        return;
      }
      // 裏で記録が続いているときは、その軌跡を閉じてしまわないようにする
      if (await _service.runningTrackId() == null) {
        await _repository.closeUnfinished();
      }
      startedAt = now();
      trackId = await _repository.startTrack(
        source: TrackSource.appGps,
        startedAt: startedAt,
      );
      if (await _service.start(trackId) case final reason?) {
        await _repository.finishTrack(trackId, startedAt);
        state = TrackRecordingIdle(error: reason);
        return;
      }
    } on Exception catch (e) {
      state = TrackRecordingIdle(error: '記録を始められませんでした($e)');
      return;
    }
    state = TrackRecordingActive(trackId: trackId, startedAt: startedAt);
  }

  /// 記録を終える。記録中でなければ何もしない。
  Future<void> stop() => _finish();

  Future<void> _finish({String? error}) async {
    final current = state;
    if (current is! TrackRecordingActive) return;

    try {
      await _service.stop();
      await _repository.finishTrack(current.trackId, now());
    } on Exception catch (e) {
      // 終了日時を付けられなくても、次に始めるときに closeUnfinished で閉じられる。
      error ??= '記録の保存に失敗しました($e)';
    }
    state = TrackRecordingIdle(error: error);
  }
}

final trackRecorderProvider =
    NotifierProvider<TrackRecorder, TrackRecordingState>(TrackRecorder.new);
