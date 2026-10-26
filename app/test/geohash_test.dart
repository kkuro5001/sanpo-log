import 'package:app/core/geo/geohash.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  test('既知の座標を geohash に変換できる', () {
    // geohash の考案者による例。Wikipedia の解説にも載っている
    expect(
      encodeGeohash(const LatLng(57.64911, 10.40744), precision: 11),
      'u4pruydqqvj',
    );
  });

  test('前方一致で親のマス目がわかる', () {
    const toyonaka = LatLng(34.7817, 135.4694);
    final full = encodeGeohash(toyonaka);
    final cell = encodeGeohash(toyonaka, precision: spotCellPrecision);

    expect(full, startsWith(cell));
  });

  test('円を覆うマス目には中心と四方の端のマス目が含まれる', () {
    const center = LatLng(34.7817, 135.4694);
    const radius = 1500.0;
    final cells = geohashesCovering(center, radius);
    final (lat: dLat, lon: dLon) = radiusInDegrees(center, radius);

    String cellOf(double lat, double lon) =>
        encodeGeohash(LatLng(lat, lon), precision: spotCellPrecision);

    expect(
      cells,
      containsAll([
        cellOf(center.latitude, center.longitude),
        cellOf(center.latitude + dLat, center.longitude),
        cellOf(center.latitude - dLat, center.longitude),
        cellOf(center.latitude, center.longitude + dLon),
        cellOf(center.latitude, center.longitude - dLon),
      ]),
    );
  });

  test('半径が小さければマス目は 1〜4 個に収まる', () {
    final cells = geohashesCovering(const LatLng(34.7817, 135.4694), 50);

    expect(cells.length, inInclusiveRange(1, 4));
  });
}
