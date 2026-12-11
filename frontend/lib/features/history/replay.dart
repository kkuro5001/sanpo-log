/// 振り返りの地図で、軌跡を測位した時刻の順に描いていく再生の計算(features.md 2-4)。
///
/// 再生の速さは、歩いた時間に比例させる。等速で [replayBaseRate] 倍(実際の 1 時間を 10 秒)にし、
/// [replaySpeeds] の倍率で速められる。線と線の間(散歩と散歩の間や、記録が途切れた間)は
/// 何も描かれずに待つだけになるので、再生の時間には含めずに飛ばす([ReplayTimeline])。
///
/// 再生の時間軸は、ノイズを除く前の、記録したすべての点(精度の悪い点も含む)で作る。
/// ノイズを除いた線が途切れていても、最初の点から時刻の順に途切れずに描いていくため。
/// 常に記録するので(ADR 0026)一日の中には長く止まっていた間があり、
/// [replayMaxPause] より長く点が来なかった間も飛ばす(その間の 2 点は一度に線でつながる)。
///
/// 使い方: history_screen.dart の地図で、記録したすべての点から [ReplayTimeline] を作り、
/// 再生の経過時間を [ReplayTimeline.timeAt] で時刻に直し、[linesUntil] でその時刻までの線にする
/// (すべての点の線と、ノイズを除いた線の両方に使う)。
/// 色は全体の時刻の範囲で決めるため、`timeGradientLines` に全体の `span` を渡す。
library;

import 'package:latlong2/latlong.dart';

import '../tracks/track.dart';

/// 等速での再生の倍率。実際の 1 時間を 10 秒で描く。
const replayBaseRate = 360;

/// 選べる再生の速さ(等速に対する倍率)。ボタンを押すたびに順に切り替わる。
const replaySpeeds = [1, 2, 4, 8];

/// これより長く点が来なかった間は、再生の時間に含めずに飛ばす。
/// 歩いている間は 5 m ごと(数秒おき)に点が来る。止まっている間の控えめな測位でも
/// 1 分おきなので(position_source.dart)、それより十分長くし、信号待ちほどの間は飛ばさずに待つ。
const replayMaxPause = Duration(minutes: 5);

/// 線(時刻順の点の列)を並べた、再生の時間軸。
///
/// 再生の経過時間は、線ごとの最初の点から最後の点までの時間を、古い線から順につないだもの。
/// [maxPause] を渡すと、線の中でそれより長く点の間が空いたところも飛ばす。
class ReplayTimeline {
  ReplayTimeline(List<List<TrackPoint>> lines, {Duration? maxPause})
    : _spans = [for (final l in lines) ..._spansOf(l, maxPause)]
        ..sort((a, b) => a.start.compareTo(b.start));

  /// 線 [line] の、再生する時間の区切り。[maxPause] より長く空いた間で分ける。
  static List<({DateTime start, DateTime end})> _spansOf(
    List<TrackPoint> line,
    Duration? maxPause,
  ) {
    if (line.isEmpty) return const [];
    final spans = <({DateTime start, DateTime end})>[];
    var start = line.first.recordedAt;
    for (var i = 1; i < line.length; i++) {
      final a = line[i - 1].recordedAt;
      final b = line[i].recordedAt;
      if (maxPause != null && b.difference(a) > maxPause) {
        spans.add((start: start, end: a));
        start = b;
      }
    }
    spans.add((start: start, end: line.last.recordedAt));
    return spans;
  }

  final List<({DateTime start, DateTime end})> _spans;

  /// 再生にかかる時間の合計(等速、倍率をかける前の実際の時間)。線がなければ 0。
  Duration get total =>
      _spans.fold(Duration.zero, (d, s) => d + s.end.difference(s.start));

  /// 経過時間 [elapsed] のときに描き終えている時刻。線がなければ null。
  ///
  /// 0 以下は最初の点の時刻、[total] 以上は最後の点の時刻になる。
  DateTime? timeAt(Duration elapsed) {
    if (_spans.isEmpty) return null;
    var rest = elapsed;
    for (final s in _spans) {
      final length = s.end.difference(s.start);
      if (rest <= length) {
        return s.start.add(rest.isNegative ? Duration.zero : rest);
      }
      rest -= length;
    }
    return _spans.last.end;
  }
}

/// [lines] のうち、時刻 [time] までに測位した部分。
///
/// [time] が点と点の間にあるときは、2 点の間を時刻の割合で補った点を最後に足し、線が
/// なめらかに伸びるようにする。補った点の精度は手前の点のものを使う。
/// 1 点も含まれない線は除く。
List<List<TrackPoint>> linesUntil(List<List<TrackPoint>> lines, DateTime time) {
  final result = <List<TrackPoint>>[];
  for (final line in lines) {
    if (line.isEmpty || line.first.recordedAt.isAfter(time)) continue;
    final kept = <TrackPoint>[];
    for (final p in line) {
      if (p.recordedAt.isAfter(time)) {
        final a = kept.last;
        if (time.isAfter(a.recordedAt)) {
          kept.add(_between(a, p, time));
        }
        break;
      }
      kept.add(p);
    }
    result.add(kept);
  }
  return result;
}

/// [a] と [b] の間の、時刻 [time] の点。
TrackPoint _between(TrackPoint a, TrackPoint b, DateTime time) {
  final whole = b.recordedAt.difference(a.recordedAt).inMicroseconds;
  final t = time.difference(a.recordedAt).inMicroseconds / whole;
  return TrackPoint(
    recordedAt: time,
    position: LatLng(
      a.position.latitude + (b.position.latitude - a.position.latitude) * t,
      a.position.longitude + (b.position.longitude - a.position.longitude) * t,
    ),
    accuracy: a.accuracy,
  );
}
