/// 軌跡の GPS ノイズを除き、地図に描く線にする(features.md 2-2、logic.md 6)。
///
/// 保存した点は測位したままの値で、書き換えない(ADR 0015)。ノイズ除去は読むたびに
/// [cleanTrack] で行う(間引く前までなら [removeNoise])。散歩 1 回分(軌跡 1 つ)の点を時刻順に渡すと、線にする区間の
/// リストを返す。手順は次のとおり(docs/adr/0019-clean-gps-noise-when-reading.md、
/// 乗り物の区間は docs/adr/0024-split-vehicle-sections-from-walks.md)。
///
/// 1. 精度(`accuracy`)が [TrackCleaningOptions.maxAccuracyMeters] より悪い点を外す
/// 2. 直前に残した点からの速さが、徒歩ではありえない
///    [TrackCleaningOptions.maxSpeedMps] を超える点を外す(飛んだ点)。
///    外れた点どうしが乗り物としてありうる速さ([TrackCleaningOptions.maxVehicleSpeedMps] 以下)で
///    つながり、全体としても徒歩より速く、それが [TrackCleaningOptions.minVehiclePoints] 点続いたら、
///    電車などに乗ったとみなして乗り物の区間にする。乗り物の区間は、徒歩の速さの点が
///    [TrackCleaningOptions.minWalkPointsAfterVehicle] 点続いたら降りたとみなして終える。
///    乗り物でもないのに続けて [TrackCleaningOptions.maxConsecutiveRejects] 回外れたら、
///    外れていたのは直前に残した点のほうとみなし、そこから線を分ける
/// 3. [TrackCleaningOptions.gapSeconds] より長く点がなく、その間に
///    [TrackCleaningOptions.gapDistanceMeters] より離れていたら、記録が途切れたとみなして
///    線を分ける(トンネルや地下で測位できなかった区間を直線でつながない)。
///    立ち止まっている間は `distanceFilter` で点が出ないので、時間だけでは分けない
/// 4. 区間ごとに Douglas-Peucker で点を間引く([TrackCleaningOptions.simplifyToleranceMeters])
///
/// [cleanTrack] と [removeNoise] は歩いた区間だけを返す(地図の色の線・距離・滞在・再生に使う)。
/// 乗り物の区間も要るときは [cleanSections] / [splitSections] を使う。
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
    this.maxVehicleSpeedMps = 90,
    this.minVehiclePoints = 6,
    this.minWalkPointsAfterVehicle = 6,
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

  /// 続けてこの回数だけ速すぎる点が来たら、そこから線を分け直す(乗り物とみなせないとき)。
  final int maxConsecutiveRejects;

  /// 乗り物としてありうる速さの上限(m/s)。新幹線の最高速度(320km/h ≒ 89m/s)に合わせた。
  /// これより速く動いたことになる点は、乗り物に乗っていても飛んだ点として外す。
  final double maxVehicleSpeedMps;

  /// 徒歩より速い点がこの数だけ続いたら、乗り物に乗ったとみなす。5 秒間隔なら 30 秒ほど。
  final int minVehiclePoints;

  /// 乗り物の区間で、徒歩の速さの点がこの数だけ続いたら、降りたとみなす。
  /// 止まっている電車からは点が出ない(`distanceFilter`)ので、駅に止まっただけでは降りたことにならない。
  final int minWalkPointsAfterVehicle;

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

/// 区間の動き方。
enum MovementKind {
  /// 歩いた区間。地図の色の線・距離・滞在・再生に使う。
  walk,

  /// 電車・新幹線・車などに乗っていた区間。地図に灰色の破線で描くだけにする。
  vehicle,
}

/// 動き方ごとに分けた区間(時刻順の点)。
class TrackSection {
  const TrackSection(this.kind, this.points);

  final MovementKind kind;
  final List<TrackPoint> points;
}

/// 散歩 1 回分の [points](時刻順)からノイズを除き、歩いた区間と乗り物の区間に分ける
/// (手順 1〜3。間引きはしない)。点が 2 つ未満の区間は線にならないので含めない
/// (2 点以上の区間が 1 つもなければ、最初の区間をそのまま返す)。
List<TrackSection> splitSections(
  List<TrackPoint> points, {
  TrackCleaningOptions options = const TrackCleaningOptions(),
}) {
  final sections = <TrackSection>[];
  var kind = MovementKind.walk;
  var current = <TrackPoint>[];
  // 歩いているとき: 速すぎて外した点(乗り物に乗ったかもしれない)。
  // 乗り物のとき: 徒歩の速さの点(降りたかもしれない)。
  var pending = <TrackPoint>[];
  // pending の点どうしが、乗り物としてありうる速さでつながっているか
  var pendingCoherent = true;
  // 乗り物のとき、続けて速すぎた点の数
  var rejects = 0;

  void start(MovementKind k, List<TrackPoint> first) {
    if (current.isNotEmpty) sections.add(TrackSection(kind, current));
    kind = k;
    current = first;
    pending = [];
    pendingCoherent = true;
    rejects = 0;
  }

  double metersBetween(TrackPoint a, TrackPoint b) =>
      _distance.as(LengthUnit.Meter, a.position, b.position);
  double secondsBetween(TrackPoint a, TrackPoint b) =>
      b.recordedAt.difference(a.recordedAt).inMilliseconds / 1000;
  double speed(TrackPoint a, TrackPoint b) {
    final s = secondsBetween(a, b);
    return s > 0 ? metersBetween(a, b) / s : double.infinity;
  }

  bool isGap(TrackPoint a, TrackPoint b) =>
      secondsBetween(a, b) > options.gapSeconds &&
      metersBetween(a, b) > options.gapDistanceMeters;

  for (final p in points) {
    if (p.accuracy > options.maxAccuracyMeters) continue;
    if (current.isEmpty) {
      current.add(p);
      continue;
    }
    final last = current.last;
    if (secondsBetween(last, p) <= 0 && metersBetween(last, p) == 0) {
      continue; // 同じ時刻・同じ場所の重複
    }

    if (kind == MovementKind.walk) {
      if (speed(last, p) <= options.maxSpeedMps) {
        pending = []; // 外した点は飛んだ点だった
        pendingCoherent = true;
        if (isGap(last, p)) {
          start(MovementKind.walk, [p]);
        } else {
          current.add(p);
        }
        continue;
      }
      final previous = pending.isEmpty ? last : pending.last;
      if (speed(previous, p) > options.maxVehicleSpeedMps) {
        pendingCoherent = false;
      }
      pending.add(p);
      final fast =
          pending.length >= 2 &&
          speed(pending.first, pending.last) > options.maxSpeedMps;
      if (pendingCoherent && fast) {
        if (pending.length >= options.minVehiclePoints) {
          // 乗った。途切れていなければ、乗る前の最後の点からつなぐ
          start(MovementKind.vehicle, [
            if (!isGap(last, pending.first)) last,
            ...pending,
          ]);
        }
        continue; // 乗り物かどうか、まだ分からない
      }
      if (pending.length >= options.maxConsecutiveRejects) {
        // 外れていたのは直前に残した点のほうとみなし、そこから線を分ける
        start(MovementKind.walk, [p]);
      }
      continue;
    }

    // 乗り物に乗っているとき
    final previous = pending.isEmpty ? last : pending.last;
    final s = speed(previous, p);
    if (s > options.maxVehicleSpeedMps) {
      rejects++;
      if (rejects >= options.maxConsecutiveRejects) {
        current.addAll(pending);
        start(MovementKind.walk, [p]);
      }
      continue;
    }
    rejects = 0;
    if (isGap(previous, p)) {
      // トンネルなどで途切れた。降りたかどうか分からないので、歩きとして始め直す
      // (乗り物のままなら、続く点からもう一度乗り物と分かる)
      current.addAll(pending);
      start(MovementKind.walk, [p]);
      continue;
    }
    if (s <= options.maxSpeedMps) {
      pending.add(p);
      if (pending.length >= options.minWalkPointsAfterVehicle) {
        // 降りた。乗り物の最後の点から歩きの線を始める
        start(MovementKind.walk, [last, ...pending]);
      }
      continue;
    }
    // 駅で止まる前後などの遅い点も、まだ乗っていた
    current
      ..addAll(pending)
      ..add(p);
    pending = [];
  }
  // 乗り物のまま終わったときの遅い点は、まだ乗っていたものとして含める
  if (kind == MovementKind.vehicle) current.addAll(pending);
  if (current.isNotEmpty) sections.add(TrackSection(kind, current));

  final lines = sections.where((s) => s.points.length >= 2).toList();
  if (lines.isEmpty) return sections.take(1).toList(growable: false);
  return lines;
}

/// [cleanTrack] のうち、間引く前(手順 1〜3)まで。外れた点を除き、途切れで区間に分ける。
/// 乗り物の区間は含めない。
/// 滞在の検出(stay_detector.dart)のように、点の時刻の密度が要る処理で使う。
List<List<TrackPoint>> removeNoise(
  List<TrackPoint> points, {
  TrackCleaningOptions options = const TrackCleaningOptions(),
}) => [
  for (final s in splitSections(points, options: options))
    if (s.kind == MovementKind.walk) s.points,
];

/// [splitSections] の区間を、それぞれ Douglas-Peucker で間引く。歩いた区間も乗り物の区間も含む。
List<TrackSection> cleanSections(
  List<TrackPoint> points, {
  TrackCleaningOptions options = const TrackCleaningOptions(),
}) => [
  for (final s in splitSections(points, options: options))
    TrackSection(
      s.kind,
      simplifyPoints(s.points, options.simplifyToleranceMeters),
    ),
];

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
