/// 軌跡から「滞在」(一定の範囲に一定の時間とどまった区間)を見つける(features.md 2-3、logic.md 7)。
///
/// 散歩 1 回分の点を時刻順に渡すと、[detectStays] が滞在のリストを時刻順に返す。
/// 保存した点は書き換えず、読むたびに求める(ADR 0015)。手順は
/// docs/adr/0021-detect-stays-from-gaps-and-radius.md を参照。
///
/// 1. ノイズを除く(track_cleaner.dart の [removeNoise]。間引きはしない)
/// 2. ある点から [StayDetectionOptions.radiusMeters] 以内に続く点をまとめる
/// 3. まとめた点の前後から、歩いている点([StayDetectionOptions.movingSpeedMps] より速く
///    次の点へ動いた点)を削る。範囲に入る手前・出たあとの歩いている点を滞在に含めないため
/// 4. 残った点の最初の時刻から、範囲を出た時刻までが
///    [StayDetectionOptions.minDuration] 以上なら滞在とする
/// 5. 続けて見つかった滞在が、間 [StayDetectionOptions.mergeGap] 以内・中心どうしが
///    [StayDetectionOptions.radiusMeters] 以内なら 1 か所にまとめる(範囲の起点の取り方で、
///    1 か所の長い滞在が前後に分かれることがあるため)
///
/// 立ち止まっている間は `distanceFilter`(5m)で点が出ず、屋内では精度が落ちて点が外れる。
/// そのため、範囲内の最後の点の時刻ではなく、次に範囲の外で点が出た時刻を「出た時刻」にする。
/// ただし、次の点まで歩くのにかかる時間(距離 ÷ [StayDetectionOptions.walkingSpeedMps])は
/// 差し引く。地下鉄などで遠くへ移動したあいだを、滞在に数えないため。
///
/// 信号待ちや休憩と、店などへの立ち寄りは区別しない(どちらも同じ場所にとどまっている)。
/// 閾値は暫定。
library;

import 'package:latlong2/latlong.dart';

import 'track.dart';
import 'track_cleaner.dart';

/// 滞在の判定の閾値。
class StayDetectionOptions {
  const StayDetectionOptions({
    this.radiusMeters = 40,
    this.minDuration = const Duration(minutes: 5),
    this.walkingSpeedMps = 1.3,
    this.movingSpeedMps = 0.6,
    this.mergeGap = const Duration(seconds: 60),
    this.cleaning = const TrackCleaningOptions(),
  });

  /// 最初の点からこの距離以内に続く点を、同じ場所にいたとみなす(m)。
  /// 精度(屋外で 15m 以内)のぶれと、店の中や公園の一角を歩き回る広さを含める。
  final double radiusMeters;

  /// これより長くとどまったら滞在とする。信号待ち(1〜2 分)を含めない長さ。
  final Duration minDuration;

  /// 範囲を出てから次の点までにかかった時間を見積もる速さ(m/s)。
  final double walkingSpeedMps;

  /// 次の点までこれより速く動いた点は、歩いている点とみなす(m/s)。徒歩(約 1.3m/s)より遅く、
  /// 店の中などを歩き回る点(30 秒で 10m ほど)より速い値。
  final double movingSpeedMps;

  /// 続けて見つかった滞在の間がこれ以内なら、まとめる候補にする。
  final Duration mergeGap;

  /// 先に行うノイズ除去の閾値。
  final TrackCleaningOptions cleaning;
}

/// 1 か所の滞在。
class Stay {
  const Stay({
    required this.center,
    required this.startedAt,
    required this.endedAt,
    required this.pointCount,
  });

  /// 滞在中の点の平均の位置。
  final LatLng center;

  /// 着いた時刻(範囲内の最初の点の時刻)。
  final DateTime startedAt;

  /// 出た時刻(見積もり)。
  final DateTime endedAt;

  /// 滞在中の点の数。立ち止まっていると点が出ないので、1 点のこともある。
  final int pointCount;

  Duration get duration => endedAt.difference(startedAt);
}

const _distance = Distance();

double _meters(LatLng a, LatLng b) => _distance.as(LengthUnit.Meter, a, b);

/// 散歩 1 回分の [points](時刻順)から滞在を見つけ、時刻順に返す。
List<Stay> detectStays(
  List<TrackPoint> points, {
  StayDetectionOptions options = const StayDetectionOptions(),
}) {
  // 途切れで分けた区間はつなぎ直す。途切れは 50m 以上離れているので、
  // 区間をまたいで同じ範囲にまとまることはない
  final p = [
    for (final s in removeNoise(points, options: options.cleaning)) ...s,
  ];
  bool moving(int k) {
    final seconds =
        p[k + 1].recordedAt.difference(p[k].recordedAt).inMilliseconds / 1000;
    final meters = _meters(p[k].position, p[k + 1].position);
    return seconds <= 0 || meters / seconds > options.movingSpeedMps;
  }

  final stays = <Stay>[];
  var i = 0;
  while (i < p.length) {
    var j = i + 1;
    while (j < p.length &&
        _meters(p[i].position, p[j].position) <= options.radiusMeters) {
      j++;
    }
    // p[i]〜p[j - 1] が範囲内。前後の歩いている点を削り、p[first]〜p[last] を残す
    var first = i;
    var last = j - 1;
    while (first < last && moving(first)) {
      first++;
    }
    while (last > first && moving(last - 1)) {
      last--;
    }
    // 出た時刻: 次の点(削った点か、範囲を出たあとの点)の時刻から、そこまで歩いた分を引く。
    // 範囲内の最後の点より前にはしない
    var endedAt = p[last].recordedAt;
    if (last + 1 < p.length) {
      final next = p[last + 1];
      final walkMillis =
          _meters(p[last].position, next.position) /
          options.walkingSpeedMps *
          1000;
      final left = next.recordedAt.subtract(
        Duration(milliseconds: walkMillis.round()),
      );
      if (left.isAfter(endedAt)) endedAt = left;
    }
    final startedAt = p[first].recordedAt;
    if (endedAt.difference(startedAt) < options.minDuration) {
      i++;
      continue;
    }
    final stay = _stay(p.sublist(first, last + 1), startedAt, endedAt);
    if (stays.isNotEmpty &&
        stay.startedAt.difference(stays.last.endedAt) <= options.mergeGap &&
        _meters(stays.last.center, stay.center) <= options.radiusMeters) {
      final previous = stays.removeLast();
      stays.add(_merge(previous, stay));
    } else {
      stays.add(stay);
    }
    i = j;
  }
  return stays;
}

Stay _stay(List<TrackPoint> inside, DateTime startedAt, DateTime endedAt) =>
    Stay(
      center: LatLng(
        inside.fold(0.0, (s, q) => s + q.position.latitude) / inside.length,
        inside.fold(0.0, (s, q) => s + q.position.longitude) / inside.length,
      ),
      startedAt: startedAt,
      endedAt: endedAt,
      pointCount: inside.length,
    );

/// 2 つの滞在をまとめる。中心は点の数で重みを付けた平均。
Stay _merge(Stay a, Stay b) {
  final n = a.pointCount + b.pointCount;
  return Stay(
    center: LatLng(
      (a.center.latitude * a.pointCount + b.center.latitude * b.pointCount) / n,
      (a.center.longitude * a.pointCount + b.center.longitude * b.pointCount) /
          n,
    ),
    startedAt: a.startedAt,
    endedAt: b.endedAt,
    pointCount: n,
  );
}
