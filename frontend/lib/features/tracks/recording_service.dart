/// 記録(測位と点の保存)をどこで動かすかの切り替え。
///
/// - Android: [ForegroundTaskRecordingService](background_recording.dart)。フォアグラウンド
///   サービスの裏の処理で記録するので、アプリを閉じても・OS にアプリを終了させられても続く(ADR 0018)
/// - iOS・Web など: [InProcessRecordingService]。アプリの中で記録する。画面を消しても続くが、
///   アプリを閉じると止まる
///
/// 記録の開始・終了と画面の状態は track_recorder.dart が持ち、このインターフェース越しに使う。
/// テストでは [InProcessRecordingService] に偽の測位を渡すか、偽物に差し替える。
library;

import 'dart:async';

import 'position_source.dart';
import 'recording_session.dart';
import 'track.dart';
import 'track_repository.dart';

/// 記録中に起きたこと。
sealed class RecordingEvent {
  const RecordingEvent(this.trackId);
  final String trackId;
}

/// 点を保存した。[count] はここまでの点の数。
class RecordingPointsSaved extends RecordingEvent {
  const RecordingPointsSaved(super.trackId, this.count);
  final int count;
}

/// 測位が止まった・保存できなかったため、記録が止まった。
class RecordingFailed extends RecordingEvent {
  const RecordingFailed(super.trackId, this.reason);
  final String reason;
}

/// 日が変わったので、軌跡 [trackId] を閉じて新しい軌跡 [newTrackId] に記録を続けている。
class RecordingTrackChanged extends RecordingEvent {
  const RecordingTrackChanged(super.trackId, this.newTrackId, this.startedAt);
  final String newTrackId;
  final DateTime startedAt;
}

abstract class RecordingService {
  /// 今記録している軌跡の ID。記録していなければ null。
  /// アプリを開き直したときに、記録中の表示に戻すために使う。
  Future<String?> runningTrackId();

  /// 軌跡 [trackId] の記録を始める。始められなかったときは理由を返す。
  Future<String?> start(String trackId);

  /// 記録を終える。点の書き込みが終わるまで待つ。
  Future<void> stop();

  Stream<RecordingEvent> get events;

  /// 使い終わったときに呼ぶ(購読の解除など)。
  void dispose();
}

/// アプリの中で記録する。画面(Flutter のエンジン)が動いている間だけ記録できる。
///
/// 保存先と測位の取得元は、記録を始めるときに初めて作る(関数で受け取る)。
/// 作っただけで DB に接続しないようにするため。
class InProcessRecordingService implements RecordingService {
  InProcessRecordingService({required this._repository, required this._source});

  final TrackRepository Function() _repository;
  final PositionSource Function() _source;
  final _events = StreamController<RecordingEvent>.broadcast();
  RecordingSession? _session;

  @override
  Stream<RecordingEvent> get events => _events.stream;

  @override
  Future<String?> runningTrackId() async => _session?.trackId;

  @override
  Future<String?> start(String trackId) async {
    if (_session != null) return 'すでに記録しています';
    final repository = _repository();
    final Track? track;
    try {
      track = await repository.fetchTrack(trackId);
    } on Exception catch (e) {
      return '記録を始められませんでした($e)';
    }
    if (_session != null) return 'すでに記録しています';
    late final RecordingSession session;
    session = _session = RecordingSession(
      repository: repository,
      source: _source(),
      trackId: trackId,
      startedAt: track?.startedAt,
      onPointSaved: (count) =>
          _events.add(RecordingPointsSaved(session.trackId, count)),
      onFailed: (reason) {
        _session = null;
        _events.add(RecordingFailed(session.trackId, reason));
      },
      onTrackChanged: (previous, next, startedAt) =>
          _events.add(RecordingTrackChanged(previous, next, startedAt)),
    )..start();
    return null;
  }

  @override
  Future<void> stop() async {
    final session = _session;
    _session = null;
    await session?.stop();
  }

  @override
  void dispose() {
    unawaited(_session?.stop());
    _session = null;
    unawaited(_events.close());
  }
}
