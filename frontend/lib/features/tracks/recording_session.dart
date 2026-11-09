/// 記録中の 1 回分の処理。測位を購読し、届いた点を順番どおりに 1 件ずつ DB に保存する。
///
/// 記録をどこで動かすか(アプリの中か、Android のフォアグラウンドサービスの裏の処理か)に
/// かかわらず、点を保存する部分はこれを使う(recording_service.dart・background_recording.dart)。
/// 画面の状態は持たず、保存した点の数と失敗をコールバックで知らせる。
///
///   final session = RecordingSession(repository: ..., source: ..., trackId: id,
///       onPointSaved: (count) {...}, onFailed: (reason) {...})..start();
///   await session.stop();   // 書き込みが終わるまで待つ
library;

import 'dart:async';

import 'position_source.dart';
import 'track.dart';
import 'track_repository.dart';

class RecordingSession {
  RecordingSession({
    required this._repository,
    required this._source,
    required this.trackId,
    required this.onPointSaved,
    required this.onFailed,
    this.initialCount = 0,
  }) : _count = initialCount;

  final TrackRepository _repository;
  final PositionSource _source;
  final String trackId;

  /// 点を 1 件保存するたびに、ここまでの点の数を知らせる。
  final void Function(int count) onPointSaved;

  /// 測位が止まった・保存できなかったときに理由を知らせる。知らせたあとは測位をやめている。
  final void Function(String reason) onFailed;

  /// 続きから記録するとき(裏の処理が OS に作り直されたときなど)の、すでにある点の数。
  final int initialCount;

  StreamSubscription<TrackPoint>? _subscription;
  int _count;
  bool _failed = false;

  /// 点の書き込みを順番どおりに行うための待ち行列。
  /// 終えるときは、ここまでの書き込みが終わってから返す。
  Future<void> _writes = Future.value();

  int get pointCount => _count;

  void start() {
    _subscription = _source.watch().listen(
      _save,
      onError: (Object e) => _fail('測位が止まったため記録を終えました($e)'),
    );
  }

  /// 測位をやめ、書き込みが終わるまで待つ。
  Future<void> stop() async {
    await _subscription?.cancel();
    _subscription = null;
    await _writes;
  }

  void _save(TrackPoint point) {
    _writes = _writes.then((_) async {
      if (_failed) return;
      try {
        await _repository.addPoint(trackId, point);
      } on Exception catch (e) {
        // 書き込めないまま測位を続けても電池を使うだけなので止める
        _fail('点を保存できなかったため記録を終えました($e)');
        return;
      }
      _count++;
      onPointSaved(_count);
    });
  }

  void _fail(String reason) {
    if (_failed) return;
    _failed = true;
    unawaited(_subscription?.cancel());
    _subscription = null;
    onFailed(reason);
  }
}
