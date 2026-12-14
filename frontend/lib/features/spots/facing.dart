/// 端末が向いている方向にあるスポットだけを出すための、向きの読み取りと判定
/// (features.md 1-10、ADR 0041)。
///
/// 向きは端末のコンパス(flutter_compass)で読む。北を 0 とした時計回りの度で、
/// [headingStep] 度ごとに丸めてから流す(細かく揺れるたびに地図の印を描き直さないため)。
/// コンパスのない端末と Web では null を流し、絞り込みは掛けない。
/// Android の向きは磁北が基準で、真北とは関西で 8 度ほどずれるが、扇の幅に比べて小さいので直さない。
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_compass/flutter_compass.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

/// 向いている方向として扱う扇の、片側の角度(度)。左右 45 度、合わせて 90 度。
const facingHalfAngle = 45.0;

/// これより近いスポットは向きに関係なく出す(m)。目の前のものは方位が定まらないため。
const facingNearMeters = 30.0;

/// 向きを丸める幅(度)。
const headingStep = 10.0;

const _distance = Distance();

/// 端末が向いている方位(度、0〜360)。わからなければ null。
final headingProvider = StreamProvider<double?>((ref) {
  if (kIsWeb) return Stream.value(null);
  final events = FlutterCompass.events;
  if (events == null) return Stream.value(null);
  return events
      .map((e) => e.heading == null ? null : roundHeading(e.heading!))
      .distinct();
});

/// [degrees] を 0〜360 に収め、[headingStep] 度ごとに丸める。
double roundHeading(double degrees) {
  final rounded = (degrees / headingStep).round() * headingStep;
  return normalizeDegrees(rounded);
}

/// 角度を 0 以上 360 未満に収める。
double normalizeDegrees(double degrees) {
  final d = degrees % 360;
  return d < 0 ? d + 360 : d;
}

/// [a] と [b] の向きの差(度、0〜180)。
double angleBetween(double a, double b) {
  final d = (normalizeDegrees(a) - normalizeDegrees(b)).abs();
  return d > 180 ? 360 - d : d;
}

/// [from] に立って [heading] を向いたとき、[to] が扇の中にあるか。
/// [facingNearMeters] より近ければ、向きに関係なく true。
bool isInFacingDirection(LatLng from, LatLng to, double heading) {
  if (_distance.as(LengthUnit.Meter, from, to) < facingNearMeters) return true;
  final bearing = _distance.bearing(from, to);
  return angleBetween(bearing, heading) <= facingHalfAngle;
}

/// 地図に描く扇の両端の線の、先の点。[from] から [heading] ± [facingHalfAngle] の向きに
/// [lengthMeters] 進んだ 2 点を返す。
(LatLng left, LatLng right) facingEdges(
  LatLng from,
  double heading,
  double lengthMeters,
) => (
  _distance.offset(from, lengthMeters, heading - facingHalfAngle),
  _distance.offset(from, lengthMeters, heading + facingHalfAngle),
);

/// 方位を 8 方位の名前にする(チップに「北東」のように出すため)。
String compassPointName(double heading) {
  const names = ['北', '北東', '東', '南東', '南', '南西', '西', '北西'];
  return names[((normalizeDegrees(heading) + 22.5) ~/ 45) % 8];
}
