// 向いている方向の判定(facing.dart)と、ランダムに 1 つ選ぶ処理(pickRandomSpot)のテスト。
//
//   flutter test test/facing_test.dart

import 'dart:math';

import 'package:app/features/spots/facing.dart';
import 'package:app/features/spots/spot.dart';
import 'package:app/features/spots/spot_providers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

const _station = LatLng(34.7817, 135.4694);

NearbySpot _spot(String id) => NearbySpot(
  Spot(id: id, name: id, category: SpotCategory.park, position: _station),
  0,
);

void main() {
  test('向きの差は 0〜180 度で、北をまたいでも正しく測る', () {
    expect(angleBetween(10, 350), 20);
    expect(angleBetween(-90, 270), 0);
    expect(angleBetween(0, 180), 180);
  });

  test('向きは 10 度ごとに丸めて 0〜360 に収める', () {
    expect(roundHeading(-4), 0);
    expect(roundHeading(356), 0);
    expect(roundHeading(-94), 270);
    expect(roundHeading(44), 40);
  });

  test('北を向いていれば北のスポットは入り、南のスポットは入らない', () {
    const north = LatLng(34.7898, 135.4694); // 約 900m 北
    const south = LatLng(34.7736, 135.4694); // 約 900m 南
    expect(isInFacingDirection(_station, north, 0), isTrue);
    expect(isInFacingDirection(_station, south, 0), isFalse);
    expect(isInFacingDirection(_station, south, 180), isTrue);
  });

  test('扇は左右 45 度まで', () {
    const northEast = LatLng(34.7853, 135.4738); // 北東(約 45 度)
    expect(isInFacingDirection(_station, northEast, 10), isTrue);
    expect(isInFacingDirection(_station, northEast, 270), isFalse);
  });

  test('すぐ近くのスポットは向きに関係なく入る', () {
    const close = LatLng(34.7818, 135.4694); // 約 11m 北
    expect(isInFacingDirection(_station, close, 180), isTrue);
  });

  test('方位を 8 方位の名前にする', () {
    expect(compassPointName(0), '北');
    expect(compassPointName(350), '北');
    expect(compassPointName(45), '北東');
    expect(compassPointName(200), '南');
    expect(compassPointName(300), '北西');
  });

  test('出しているスポットからランダムに 1 つ選ぶ。なければ null', () {
    final shown = [_spot('a'), _spot('b'), _spot('c')];
    final picked = {
      for (var seed = 0; seed < 30; seed++)
        pickRandomSpot(shown, Random(seed))!.spot.id,
    };
    expect(picked, {'a', 'b', 'c'});
    expect(pickRandomSpot(const [], Random(0)), isNull);
  });

  test('「別の場所にする」では直前と同じものを選ばない。1 つしかなければそれを選ぶ', () {
    final shown = [_spot('a'), _spot('b')];
    for (var seed = 0; seed < 20; seed++) {
      expect(pickRandomSpot(shown, Random(seed), except: 'a')!.spot.id, 'b');
    }
    expect(pickRandomSpot([_spot('a')], Random(0), except: 'a')!.spot.id, 'a');
  });
}
