/// 軌跡の GPS ノイズを除き、地図に描く線にする(features.md 2-2、logic.md 6)。
///
/// 保存した点は測位したままの値で、書き換えない(ADR 0015)。ノイズ除去は読むたびに
/// [cleanTrack] で行う(間引く前までなら [removeNoise])。散歩 1 回分(軌跡 1 つ)の点を時刻順に渡すと、線にする区間の
/// リストを返す。手順は次のとおり(docs/adr/0019-clean-gps-noise-when-reading.md)。
///
/// 1. 精度(`accuracy`)が [TrackCleaningOptions.maxAccuracyMeters] より悪い点を外す
/// 2. 直前に残した点からの速さが、徒歩ではありえない
///    [TrackCleaningOptions.maxSpeedMps] を超える点を外す(飛んだ点)。
///    続けて [TrackCleaningOptions.maxConsecutiveRejects] 回外れたら、外れていたのは
///    直前に残した点のほう(または乗り物などで本当に動いた)とみなし、そこから線を分ける
/// 3. [TrackCleaningOptions.gapSeconds] より長く点がなく、その間に
///    [TrackCleaningOptions.gapDistanceMeters] より離れていたら、記録が途切れたとみなして
///    線を分ける(トンネルや地下で測位できなかった区間を直線でつながない)。
///    立ち止まっている間は `distanceFilter` で点が出ないので、時間だけでは分けない
/// 4. 区間ごとに Douglas-Peucker で点を間引く([TrackCleaningOptions.simplifyToleranceMeters])
///
/// 速さは端末が返す `speed` ではなく、点どうしの距離と時刻から計算する
/// (`speed` が取れない端末があり、飛んだ点では `speed` も当てにならないため)。
///
/// 閾値は暫定。Android 実機の 1 回の記録(docs/experiments/android-track-data.md)では
/// 精度は最大 14.7m、速さは最大 1.4m/s で、どの点も外れなかった。
library;

import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import 'track.dart';

/// ノイズ除去の閾値。
class TrackCleaningOptions {
  const TrackCleaningOptions({
    this.maxAccuracyMeters = 30,
    this.maxSpeedMps = 5,
    this.maxConsecutiveRejects = 3,
    this.gapSeconds = 60,
    this.gapDistanceMeters = 50,
    this.simplifyToleranceMeters = 3,
  });

  /// これより精度の値が大きい(悪い)点は外す(m)。
  /// 屋外の徒歩では 15m 以内に収まり、Google マップのタイムラインの生の測位は中央値 23m。
  final double maxAccuracyMeters;

  /// これより速く動いたことになる点は外す(m/s)。徒歩は約 1.3m/s、走っても 3m/s ほど。
  /// 精度 10m ほどのぶれが 5 秒間隔の点に重なっても超えない値にしている。
  final double maxSpeedMps;

  /// 続けてこの回数だけ速すぎる点が来たら、そこから線を分け直す。
  final int maxConsecutiveRejects;

  /// これより長く点がなく([gapDistanceMeters] より離れていれば)、記録が途切れたとみなす(秒)。
  final double gapSeconds;

  /// 途切れたとみなす距離(m)。
  final double gapDistanceMeters;

  /// Douglas-Peucker の許容誤差(m)。線からこれ以内の点は間引く。
  final double simplifyToleranceMeters;
}

const _distance = Distance();

/// 散歩 1 回分の [points](時刻順)からノイズを除き、線にする区間に分けて間引く。
///
/// 1 点だけの区間は線にならず、外れた点の可能性が高いので、2 点以上の区間があれば捨てる
/// (全体で 1 点しかない記録は、その 1 点を残す)。点がすべて外れたら空を返す。
List<List<TrackPoint>> cleanTrack(
  List<TrackPoint> points, {
  TrackCleaningOptions options = const TrackCleaningOptions(),
}) => [
  for (final s in removeNoise(points, options: options))
    simplifyPoints(s, options.simplifyToleranceMeters),
];

/// [cleanTrack] のうち、間引く前(手順 1〜3)まで。外れた点を除き、途切れで区間に分ける。
/// 滞在の検出(stay_detector.dart)のように、点の時刻の密度が要る処理で使う。
List<List<TrackPoint>> removeNoise(
  List<TrackPoint> points, {
  TrackCleaningOptions options = const TrackCleaningOptions(),
}) {
  final segments = <List<TrackPoint>>[];
  var current = <TrackPoint>[];
  var rejects = 0;

  void split(TrackPoint start) {
    segments.add(current);
    current = [start];
    rejects = 0;
  }

  for (final p in points) {
    if (p.accuracy > options.maxAccuracyMeters) continue;
    if (current.isEmpty) {
      current.add(p);
      continue;
    }
    final last = current.last;
    final meters = _distance.as(LengthUnit.Meter, last.position, p.position);
    final seconds =
        p.recordedAt.difference(last.recordedAt).inMilliseconds / 1000;
    if (seconds <= 0 && meters == 0) continue; // 同じ時刻・同じ場所の重複

    final speed = seconds > 0 ? meters / seconds : double.infinity;
    if (speed > options.maxSpeedMps) {
      rejects++;
      if (rejects >= options.maxConsecutiveRejects) split(p);
      continue;
    }
    rejects = 0;
    if (seconds > options.gapSeconds && meters > options.gapDistanceMeters) {
      split(p);
      continue;
    }
    current.add(p);
  }
  if (current.isNotEmpty) segments.add(current);

  final lines = segments.where((s) => s.length >= 2).toList();
  if (lines.isEmpty) return segments.take(1).toList(growable: false);
  return lines;
}

/// Douglas-Peucker で [points] を間引く。両端の点は必ず残す。
///
/// 距離は最初の点を原点にした平面(正距円筒図法)で測る。散歩 1 回の広さ(数 km)なら
/// 誤差は無視できる。
List<TrackPoint> simplifyPoints(
  List<TrackPoint> points,
  double toleranceMeters,
) {
  if (points.length <= 2) return points;
  final origin = points.first.position;
  final xy = [for (final p in points) _project(p.position, origin)];
  final keep = List.filled(points.length, false)
    ..[0] = true
    ..[points.length - 1] = true;

  // 再帰すると一日分の長い軌跡で深くなるため、範囲をスタックで持つ
  final stack = <(int, int)>[(0, points.length - 1)];
  while (stack.isNotEmpty) {
    final (first, last) = stack.removeLast();
    var farthest = -1;
    var maxDistance = toleranceMeters;
    for (var i = first + 1; i < last; i++) {
      final d = _distanceToSegment(xy[i], xy[first], xy[last]);
      if (d > maxDistance) {
        maxDistance = d;
        farthest = i;
      }
    }
    if (farthest < 0) continue;
    keep[farthest] = true;
    stack
      ..add((first, farthest))
      ..add((farthest, last));
  }
  return [
    for (var i = 0; i < points.length; i++)
      if (keep[i]) points[i],
  ];
}

/// [origin] を原点にした平面の座標(m)。x が東、y が北。
(double, double) _project(LatLng p, LatLng origin) {
  const earthRadius = 6371000.0;
  final x =
      (p.longitude - origin.longitude) *
      math.cos(origin.latitudeInRad) *
      math.pi /
      180 *
      earthRadius;
  final y = (p.latitude - origin.latitude) * math.pi / 180 * earthRadius;
  return (x, y);
}

/// 点 [p] から線分 [a]–[b] までの距離(m)。
double _distanceToSegment(
  (double, double) p,
  (double, double) a,
  (double, double) b,
) {
  final (px, py) = p;
  final (ax, ay) = a;
  final (bx, by) = b;
  final dx = bx - ax;
  final dy = by - ay;
  final lengthSquared = dx * dx + dy * dy;
  final t = lengthSquared == 0
      ? 0.0
      : (((px - ax) * dx + (py - ay) * dy) / lengthSquared).clamp(0.0, 1.0);
  final cx = ax + t * dx;
  final cy = ay + t * dy;
  return math.sqrt((px - cx) * (px - cx) + (py - cy) * (py - cy));
}

/// ノイズを除いた区間の長さの合計(m)。途切れた区間をまたぐ距離は含めない。
double cleanedLengthMeters(List<List<TrackPoint>> lines) => lines.fold(
  0.0,
  (total, l) => total + pathLengthMeters([for (final p in l) p.position]),
);
