/// 記録中の 1 回分の処理。測位を購読し、届いた点を順番どおりに 1 件ずつ DB に保存する。
///
/// 記録をどこで動かすか(アプリの中か、Android のフォアグラウンドサービスの裏の処理か)に
/// かかわらず、点を保存する部分はこれを使う(recording_service.dart・background_recording.dart)。
/// 画面の状態は持たず、保存した点の数と失敗をコールバックで知らせる。
///
/// 常に記録するので(ADR 0026)、次の 3 つもここで行う。
/// - 電池を抑える: [idleAfter] の間、点が届かなければ(5 m 動いていなければ)測位を
///   [PositionPower.saving] に切り替える。点が届いたら(動き出したら)元の細かさに戻す
/// - 一日ごとに分ける: [startedAt] を渡すと、軌跡の開始日と違う日(現地時刻)の点が届いたときに、
///   今の軌跡を前の点の時刻で閉じ、新しい軌跡を作ってそちらに保存する。[onTrackChanged] で知らせる
/// - 測位が止まっても記録を終えない(ADR 0039): 測位でエラーが出たり測位が終わったりしたら、
///   [onInterrupted] で理由を知らせ、[retryDelays] の間を空けて測位をやり直す。位置情報がオフに
///   なったときも、オンに戻ればまた点が届く。記録を終えるのは、点を保存できなかったときだけ
///
///   final session = RecordingSession(repository: ..., source: ..., trackId: id,
///       startedAt: track.startedAt,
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
    required this._trackId,
    required this.onPointSaved,
    required this.onFailed,
    this.onTrackChanged,
    this._startedAt,
    this.initialCount = 0,
    this.idleAfter = defaultIdleAfter,
    this.retryDelays = defaultRetryDelays,
    this.onInterrupted,
  }) : _count = initialCount;

  /// 点が届かなければ測位を控えめにするまでの時間の既定値。
  static const defaultIdleAfter = Duration(minutes: 3);

  /// 測位が止まったときに、やり直すまでの間の既定値。続けて止まるたびに次の値を使い、
  /// 最後の値のあとはずっと最後の値で試す。点が届いたら最初に戻る。
  static const defaultRetryDelays = [
    Duration(seconds: 30),
    Duration(minutes: 1),
    Duration(minutes: 2),
    Duration(minutes: 5),
  ];

  final TrackRepository _repository;
  final PositionSource _source;

  /// 点が 1 件届くたびに、ここまでの点の数(今の軌跡の分)を知らせる。
  final void Function(int count) onPointSaved;

  /// 点を保存できなかったときに理由を知らせる。知らせたあとは測位をやめている。
  final void Function(String reason) onFailed;

  /// 測位が止まったときに理由を知らせる。このあと [retryDelays] の間を空けて測位をやり直す。
  final void Function(String reason)? onInterrupted;

  /// 測位が止まったときに、やり直すまでの間。空にはしない。
  final List<Duration> retryDelays;

  /// 日が変わって軌跡を分けたときに、閉じた軌跡・新しい軌跡の ID と新しい軌跡の開始日時を知らせる。
  final void Function(
    String previousTrackId,
    String trackId,
    DateTime startedAt,
  )?
  onTrackChanged;

  /// 続きから記録するとき(裏の処理が OS に作り直されたときなど)の、すでにある点の数。
  final int initialCount;

  /// この間、点が届かなければ測位を [PositionPower.saving] にする。
  final Duration idleAfter;

  String _trackId;

  /// 今の軌跡の開始日時。null なら日ごとに分けない。
  DateTime? _startedAt;

  /// 最後に保存した点の測位日時。日を分けるときの、前の軌跡の終了日時にする。
  DateTime? _lastRecordedAt;

  StreamSubscription<TrackPoint>? _subscription;
  Timer? _idleTimer;

  /// 測位をやり直すまでのタイマー。止まっている間だけ動いている。
  Timer? _retryTimer;

  /// 点が届かないまま、続けて測位が止まった回数。
  int _interruptions = 0;
  var _power = PositionPower.normal;
  int _count;
  bool _failed = false;
  bool _stopped = false;

  /// 点の書き込みを順番どおりに行うための待ち行列。
  /// 終えるときは、ここまでの書き込みが終わってから返す。
  Future<void> _writes = Future.value();

  /// 今保存している軌跡の ID。日が変わると新しい軌跡になる。
  String get trackId => _trackId;

  int get pointCount => _count;

  /// 今の測位の細かさ。
  PositionPower get power => _power;

  void start() => _listen(PositionPower.normal);

  /// 測位をやめ、書き込みが終わるまで待つ。
  Future<void> stop() async {
    _stopped = true;
    _idleTimer?.cancel();
    _idleTimer = null;
    _retryTimer?.cancel();
    _retryTimer = null;
    await _subscription?.cancel();
    _subscription = null;
    await _writes;
  }

  void _listen(PositionPower power) {
    _power = power;
    _subscription = _source
        .watch(power: power)
        .listen(
          _onPoint,
          onError: (Object e) => _interrupt('測位でエラーが出ました($e)'),
          onDone: () => _interrupt('測位が終わりました'),
        );
    if (power == PositionPower.normal) _resetIdleTimer();
  }

  /// 測位の細かさを変える。購読し直すので、切り替えの間に届く点はない。
  void _switchTo(PositionPower power) {
    if (_stopped || _failed || _power == power) return;
    unawaited(_subscription?.cancel());
    _subscription = null;
    _listen(power);
  }

  void _resetIdleTimer() {
    _idleTimer?.cancel();
    _idleTimer = Timer(idleAfter, () => _switchTo(PositionPower.saving));
  }

  /// 測位が止まったとき。購読をやめ、間を空けてやり直す。
  void _interrupt(String reason) {
    if (_stopped || _failed || _retryTimer != null) return;
    _idleTimer?.cancel();
    _idleTimer = null;
    unawaited(_subscription?.cancel());
    _subscription = null;
    final delay = retryDelays[_interruptions.clamp(0, retryDelays.length - 1)];
    _interruptions++;
    onInterrupted?.call(reason);
    _retryTimer = Timer(delay, () {
      _retryTimer = null;
      if (!_stopped && !_failed) _listen(PositionPower.normal);
    });
  }

  void _onPoint(TrackPoint point) {
    _interruptions = 0;
    // 控えめな測位で点が届いた = 動き出したので、細かい測位に戻す
    if (_power == PositionPower.saving) {
      _switchTo(PositionPower.normal);
    } else {
      _resetIdleTimer();
    }
    _save(point);
  }

  void _save(TrackPoint point) {
    _writes = _writes.then((_) async {
      if (_failed) return;
      try {
        await _changeTrackIfNewDay(point.recordedAt);
        await _repository.addPoint(_trackId, point);
      } on Exception catch (e) {
        // 書き込めないまま測位を続けても電池を使うだけなので止める
        _fail('点を保存できなかったため記録を終えました($e)');
        return;
      }
      _lastRecordedAt = point.recordedAt;
      _count++;
      onPointSaved(_count);
    });
  }

  /// [recordedAt] が今の軌跡の開始日と違う日なら、今の軌跡を閉じて新しい軌跡を作る。
  Future<void> _changeTrackIfNewDay(DateTime recordedAt) async {
    final startedAt = _startedAt;
    if (startedAt == null || _sameDay(startedAt, recordedAt)) return;

    final previous = _trackId;
    await _repository.finishTrack(previous, _lastRecordedAt ?? recordedAt);
    _trackId = await _repository.startTrack(
      source: TrackSource.appGps,
      startedAt: recordedAt,
    );
    _startedAt = recordedAt;
    _count = 0;
    onTrackChanged?.call(previous, _trackId, recordedAt);
  }

  static bool _sameDay(DateTime a, DateTime b) {
    final la = a.toLocal();
    final lb = b.toLocal();
    return la.year == lb.year && la.month == lb.month && la.day == lb.day;
  }

  void _fail(String reason) {
    if (_failed) return;
    _failed = true;
    _idleTimer?.cancel();
    _idleTimer = null;
    _retryTimer?.cancel();
    _retryTimer = null;
    unawaited(_subscription?.cancel());
    _subscription = null;
    onFailed(reason);
  }
}
