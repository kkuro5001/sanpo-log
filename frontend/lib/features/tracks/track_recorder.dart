/// 散歩の記録を始める・終える処理と、記録中かどうかの状態(features.md 2-1)。
///
/// 地図画面の「記録を始める」ボタンから [TrackRecorder.start] を呼ぶと、測位の取得元
/// ([PositionSource])を購読し、届いた点をそのまま [TrackRepository] に保存し続ける。
/// [TrackRecorder.stop] で購読をやめ、軌跡に終了日時を付ける。
///
/// 記録の始め方は手動のボタンにした(ADR 0015)。前回アプリが記録中に落ちて終えられ
/// なかった軌跡は、次に記録を始めるときに閉じる。
///
/// 画面からは [trackRecorderProvider] を watch して状態を出し、notifier のメソッドを呼ぶ。
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/app_database.dart';
import 'position_source.dart';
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

/// 記録の開始・終了日時に使う時計。テストで時刻を固定するために差し替える。
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

class TrackRecorder extends Notifier<TrackRecordingState> {
  StreamSubscription<TrackPoint>? _subscription;

  /// 点の書き込みを順番どおりに行うための待ち行列。
  /// 終えるときは、ここまでの書き込みが終わってから終了日時を付ける。
  Future<void> _writes = Future.value();

  DateTime now() => ref.read(clockProvider)();

  @override
  TrackRecordingState build() {
    ref.onDispose(() => _subscription?.cancel());
    return const TrackRecordingIdle();
  }

  TrackRepository get _repository => ref.read(trackRepositoryProvider);

  /// 記録を始める。記録中・準備中なら何もしない。
  Future<void> start() async {
    if (state is! TrackRecordingIdle) return;
    state = const TrackRecordingStarting();

    final source = ref.read(positionSourceProvider);
    final String trackId;
    final DateTime startedAt;
    try {
      final reason = await source.ensureAvailable();
      if (reason != null) {
        state = TrackRecordingIdle(error: reason);
        return;
      }
      await _repository.closeUnfinished();
      startedAt = now();
      trackId = await _repository.startTrack(
        source: TrackSource.appGps,
        startedAt: startedAt,
      );
    } on Exception catch (e) {
      state = TrackRecordingIdle(error: '記録を始められませんでした($e)');
      return;
    }

    state = TrackRecordingActive(trackId: trackId, startedAt: startedAt);
    _subscription = source.watch().listen(
      (point) => _save(trackId, point),
      onError: (Object e) => _finish(error: '測位が止まったため記録を終えました($e)'),
    );
  }

  /// 記録を終える。記録中でなければ何もしない。
  Future<void> stop() => _finish();

  void _save(String trackId, TrackPoint point) {
    _writes = _writes.then((_) async {
      try {
        await _repository.addPoint(trackId, point);
      } on Exception catch (e) {
        // 書き込めないまま測位を続けても電池を使うだけなので止める。
        // _finish はこの書き込みの完了を待つため、ここでは待たずに呼ぶ。
        unawaited(_finish(error: '点を保存できなかったため記録を終えました($e)'));
        return;
      }
      final current = state;
      if (current is TrackRecordingActive && current.trackId == trackId) {
        state = current.withPointCount(current.pointCount + 1);
      }
    });
  }

  Future<void> _finish({String? error}) async {
    final current = state;
    if (current is! TrackRecordingActive) return;

    await _subscription?.cancel();
    _subscription = null;
    try {
      await _writes;
      await _repository.finishTrack(current.trackId, now());
    } on Exception catch (e) {
      // 終了日時を付けられなくても、次に始めるときに closeUnfinished で閉じられる。
      error ??= '記録の保存に失敗しました($e)';
    } finally {
      _writes = Future.value();
    }
    state = TrackRecordingIdle(error: error);
  }
}

final trackRecorderProvider =
    NotifierProvider<TrackRecorder, TrackRecordingState>(TrackRecorder.new);
