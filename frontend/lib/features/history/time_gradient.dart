/// 軌跡の線を、測位した時刻で色を変えた短い線に分ける(features.md 2-4 の時間のグラデーション)。
///
/// 振り返りの地図で、選んだ範囲の最初の時刻を [timeGradientColors] の最初の色、最後の時刻を
/// 最後の色にして、その間を時刻の割合で塗り分ける。範囲の長さによらず端から端までの色を使うので、
/// 短い散歩でも一日全体でも、どちらへ歩いたかが色で分かる。
///
/// flutter_map の `Polyline.gradientColors` は線の両端を結ぶ直線の向きにしか色を変えないため、
/// 行って戻る散歩では色が時刻と合わない。そこで点と点の間ごとに色を決め、同じ色が続く間を
/// 1 本にまとめる([timeGradientLines])。色は [timeGradientSteps] 段階に丸め、線の数を抑える。
///
/// 使い方: history_screen.dart の地図で、白い縁取りの線の上に [timeGradientLines] の線を重ねる。
library;

import 'package:flutter/painting.dart';
import 'package:latlong2/latlong.dart';

import '../tracks/track.dart';

/// 早い時刻から遅い時刻への色(青 → 紫 → 橙)。凡例にも使う。
const timeGradientColors = [
  Color(0xFF1E88E5),
  Color(0xFF8E24AA),
  Color(0xFFF4511E),
];

/// 色の段階の数。
const timeGradientSteps = 24;

/// 範囲の中の割合 [t](0〜1)の色。[timeGradientColors] の間を直線で補う。
Color timeGradientColorAt(double t) {
  final x = t.clamp(0.0, 1.0) * (timeGradientColors.length - 1);
  final i = x.floor().clamp(0, timeGradientColors.length - 2);
  return Color.lerp(timeGradientColors[i], timeGradientColors[i + 1], x - i)!;
}

/// 1 色で描く線。
typedef ColoredLine = ({List<LatLng> points, Color color});

/// [lines](時刻順の点の列のリスト)の、最初と最後の点の時刻。点がなければ null。
({DateTime start, DateTime end})? timeSpanOf(List<List<TrackPoint>> lines) {
  DateTime? start;
  DateTime? end;
  for (final line in lines) {
    for (final p in line) {
      if (start == null || p.recordedAt.isBefore(start)) start = p.recordedAt;
      if (end == null || p.recordedAt.isAfter(end)) end = p.recordedAt;
    }
  }
  return start == null ? null : (start: start, end: end!);
}

/// [lines] を、時刻で色を変えた線に分ける。点が 2 つ未満の線は描けないので含めない。
///
/// 点と点の間の色は、2 点の中間の時刻が、全体の最初〜最後の時刻のどこにあるかで決める。
/// 全体の時刻は、[span] を渡せばそれを、渡さなければ [lines] の最初と最後の点の時刻を使う。
/// 再生の途中(replay.dart)で線の一部だけを描くときも、色が変わらないよう全体の [span] を渡す。
/// 隣り合う線は端の点を共有するので、地図の上では途切れずにつながる。
List<ColoredLine> timeGradientLines(
  List<List<TrackPoint>> lines, {
  ({DateTime start, DateTime end})? span,
}) {
  span ??= timeSpanOf(lines);
  if (span == null) return const [];
  final total = span.end.difference(span.start).inMilliseconds;

  final start = span.start;

  int stepOf(TrackPoint a, TrackPoint b) {
    if (total == 0) return 0;
    final mid =
        (a.recordedAt.difference(start).inMilliseconds +
            b.recordedAt.difference(start).inMilliseconds) /
        2;
    return (mid / total * timeGradientSteps).floor().clamp(
      0,
      timeGradientSteps - 1,
    );
  }

  ColoredLine colored(List<LatLng> points, int step) => (
    points: points,
    color: timeGradientColorAt((step + 0.5) / timeGradientSteps),
  );

  final result = <ColoredLine>[];
  for (final line in lines) {
    if (line.length < 2) continue;
    var step = stepOf(line[0], line[1]);
    var points = [line[0].position, line[1].position];
    for (var i = 2; i < line.length; i++) {
      final s = stepOf(line[i - 1], line[i]);
      if (s != step) {
        result.add(colored(points, step));
        step = s;
        points = [line[i - 1].position];
      }
      points.add(line[i].position);
    }
    result.add(colored(points, step));
  }
  return result;
}
