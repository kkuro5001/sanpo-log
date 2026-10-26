import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

/// geohash の計算。地図をマス目に区切り、スポットの取得・先読みの単位にする。
///
/// 6 文字のマス目は約 1.2km × 0.6km(日本付近では東西約 1.0km)。
/// 文字数を 1 つ増やすごとにマス目は約 1/32 の面積になる。

const _base32 = '0123456789bcdefghjkmnpqrstuvwxyz';

/// スポットの取得単位にするマス目の文字数。
const spotCellPrecision = 6;

/// 座標を geohash に変換する。
String encodeGeohash(LatLng point, {int precision = 9}) {
  var minLat = -90.0, maxLat = 90.0;
  var minLon = -180.0, maxLon = 180.0;
  final buffer = StringBuffer();
  var isLon = true;
  var bits = 0;
  var value = 0;

  // 経度・緯度を交互に二分していき、5 ビットごとに 1 文字にする
  while (buffer.length < precision) {
    if (isLon) {
      final mid = (minLon + maxLon) / 2;
      if (point.longitude >= mid) {
        value = value * 2 + 1;
        minLon = mid;
      } else {
        value *= 2;
        maxLon = mid;
      }
    } else {
      final mid = (minLat + maxLat) / 2;
      if (point.latitude >= mid) {
        value = value * 2 + 1;
        minLat = mid;
      } else {
        value *= 2;
        maxLat = mid;
      }
    }
    isLon = !isLon;
    if (++bits == 5) {
      buffer.write(_base32[value]);
      bits = 0;
      value = 0;
    }
  }
  return buffer.toString();
}

/// [precision] 文字のマス目 1 つあたりの大きさ(度)。
({double lat, double lon}) geohashCellSize(int precision) {
  final totalBits = precision * 5;
  final lonBits = (totalBits + 1) ~/ 2;
  final latBits = totalBits ~/ 2;
  return (lat: 180 / math.pow(2, latBits), lon: 360 / math.pow(2, lonBits));
}

/// [center] から [radiusMeters] の円を囲む四角形の、中心からの幅(度)。
///
/// 経度 1 度あたりの距離は緯度が上がるほど縮むため、経度方向は広めになる。
({double lat, double lon}) radiusInDegrees(LatLng center, double radiusMeters) {
  const metersPerDegree = 111320.0;
  return (
    lat: radiusMeters / metersPerDegree,
    lon:
        radiusMeters /
        (metersPerDegree * math.cos(center.latitude * math.pi / 180)),
  );
}

/// [center] から [radiusMeters] の円を覆うマス目の一覧。
///
/// 円を囲む四角形に掛かるマス目をすべて返すので、四隅の余分なマス目も含む。
Set<String> geohashesCovering(
  LatLng center,
  double radiusMeters, {
  int precision = spotCellPrecision,
}) {
  final (lat: dLat, lon: dLon) = radiusInDegrees(center, radiusMeters);
  final size = geohashCellSize(precision);

  final result = <String>{};
  // マス目の大きさ刻みで走査し、端は必ず含めるため最後に境界そのものも見る
  for (var lat = center.latitude - dLat; ; lat += size.lat) {
    final clampedLat = math.min(lat, center.latitude + dLat);
    for (var lon = center.longitude - dLon; ; lon += size.lon) {
      final clampedLon = math.min(lon, center.longitude + dLon);
      result.add(
        encodeGeohash(LatLng(clampedLat, clampedLon), precision: precision),
      );
      if (clampedLon >= center.longitude + dLon) break;
    }
    if (clampedLat >= center.latitude + dLat) break;
  }
  return result;
}
