// 地図の部品(core/map/)のテスト。
//
// Google マップはテストの中では描けないので、画面から受け取った線を Google マップの線に
// 変える部分(重ねる順・太さ・破線)と、点を囲む範囲の計算を確かめる。
// どちらの地図で描くかの決め方も確かめる。
//
//   flutter test test/sanpo_map_test.dart

import 'package:app/core/map/google_map_view.dart';
import 'package:app/core/map/sanpo_map.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as gm;
import 'package:latlong2/latlong.dart';

const _a = LatLng(34.70, 135.49);
const _b = LatLng(34.71, 135.50);
const _c = LatLng(34.69, 135.52);

void main() {
  test('線は何枚目のレイヤーかを重ねる順にし、太さに画面の倍率をかける', () {
    final lines = googleLines([
      [
        const MapLine(points: [_a, _b], color: Colors.white, width: 9),
      ],
      [
        const MapLine(points: [_a, _b, _c], color: Colors.red, width: 5),
        const MapLine(points: [_c], color: Colors.red, width: 5),
      ],
    ], 2.5);

    // 1 点だけの線は描けないので除く
    expect(lines, hasLength(2));
    final byZ = {for (final l in lines) l.zIndex: l};
    expect(byZ[0]!.width, 23); // 9 × 2.5 を丸める
    expect(byZ[0]!.color, Colors.white);
    expect(byZ[1]!.width, 13); // 5 × 2.5 を丸める
    expect(byZ[1]!.points, hasLength(3));
    expect(byZ[1]!.points.first, gm.LatLng(_a.latitude, _a.longitude));
    expect(byZ[1]!.patterns, isEmpty);
  });

  test('破線の線には、倍率をかけた長さの破線の模様を付ける', () {
    final lines = googleLines([
      [
        const MapLine(
          points: [_a, _b],
          color: Colors.blueGrey,
          width: 4,
          dashed: true,
        ),
      ],
    ], 2);

    // PatternItem は == で比べられないので、JSON の形で比べる
    expect(
      [for (final p in lines.single.patterns) p.toJson()],
      [gm.PatternItem.dash(20).toJson(), gm.PatternItem.gap(16).toJson()],
    );
  });

  test('点を囲む範囲は、南西と北東の端を取る', () {
    final bounds = boundsOf([_a, _b, _c]);

    expect(bounds.southwest, gm.LatLng(_c.latitude, _a.longitude));
    expect(bounds.northeast, gm.LatLng(_b.latitude, _c.longitude));
  });

  test('Android・iOS では Google マップ、それ以外では OSM で描く', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(container.read(mapRendererProvider), MapRenderer.google);

    container.invalidate(mapRendererProvider);
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    expect(container.read(mapRendererProvider), MapRenderer.osm);
  });
}
