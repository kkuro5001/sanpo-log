/// 振り返りの地図で、軌跡を測位した時刻の順に描いていく再生の計算(features.md 2-4)。
///
/// 再生の速さは、歩いた時間に比例させる。等速で [replayBaseRate] 倍(実際の 1 時間を 10 秒)にし、
/// [replaySpeeds] の倍率で速められる。線と線の間(散歩と散歩の間や、記録が途切れた間)は
/// 何も描かれずに待つだけになるので、再生の時間には含めずに飛ばす([ReplayTimeline])。
///
/// 使い方: history_screen.dart の地図で、ノイズを除いた線から [ReplayTimeline] を作り、
/// 再生の経過時間を [ReplayTimeline.timeAt] で時刻に直し、[linesUntil] でその時刻までの線にする。
/// 色は全体の時刻の範囲で決めるため、`timeGradientLines` に全体の `span` を渡す。
library;

import 'package:latlong2/latlong.dart';

import '../tracks/track.dart';

/// 等速での再生の倍率。実際の 1 時間を 10 秒で描く。
const replayBaseRate = 360;

/// 選べる再生の速さ(等速に対する倍率)。ボタンを押すたびに順に切り替わる。
const replaySpeeds = [1, 2, 4, 8];

/// 線(時刻順の点の列)を並べた、再生の時間軸。
///
/// 再生の経過時間は、線ごとの最初の点から最後の点までの時間を、古い線から順につないだもの。
class ReplayTimeline {
  ReplayTimeline(List<List<TrackPoint>> lines)
    : _spans = [
        for (final l in lines)
          if (l.isNotEmpty) (start: l.first.recordedAt, end: l.last.recordedAt),
      ]..sort((a, b) => a.start.compareTo(b.start));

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
