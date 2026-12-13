// ホーム画面(HomeMapScreen)の表示状態のテスト。
//
// 提案一覧シートが「検索中」「0 件」「結果あり」を見分けられる表示になっているかを確かめる。
// 検索結果(spotsInRadiusProvider)と現在地は差し替えるため、DB や API・位置情報は使わない。
// 地図タイルは読み込みに失敗するが、テストの判定には影響しない。
//
//   flutter test test/home_map_screen_test.dart

import 'dart:async';

import 'package:app/core/map/sanpo_map.dart';
import 'package:app/features/home/home_map_screen.dart';
import 'package:app/features/location/location_providers.dart';
import 'package:app/features/spots/spot.dart';
import 'package:app/features/spots/spot_providers.dart';
import 'package:app/features/tracks/track_recorder.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

Widget _app(Future<List<NearbySpot>> Function() search) => ProviderScope(
  overrides: [
    // 地図は OSM で描く(Google マップはテストの中では描けない)
    mapRendererProvider.overrideWithValue(MapRenderer.osm),
    // 記録は自動で始めない(端末の GPS と DB を使わない)
    autoStartRecordingProvider.overrideWithValue(false),
    currentLocationProvider.overrideWith(
      (ref) async => const LocationAvailable(LatLng(34.7817, 135.4694)),
    ),
    spotsInRadiusProvider.overrideWith((ref) => search()),
  ],
  child: const MaterialApp(home: HomeMapScreen()),
);

/// スマホ相当の画面サイズにする。既定の 800×600 だと下部シートが低すぎて一覧が描かれない。
void _phoneSize(WidgetTester tester) {
  tester.view.physicalSize = const Size(420, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('検索が終わるまでは「0 件」ではなく探している最中と出す', (tester) async {
    _phoneSize(tester);
    final search = Completer<List<NearbySpot>>();
    await tester.pumpWidget(_app(() => search.future));
    await tester.pump();

    expect(find.text('近くの寄り道を探しています…'), findsOneWidget);
    expect(find.textContaining('提案できるスポットがありません'), findsNothing);

    search.complete(const [
      NearbySpot(
        Spot(
          id: 'n1',
          name: '近い公園',
          category: SpotCategory.park,
          position: LatLng(34.7820, 135.4694),
        ),
        33,
      ),
    ]);
    await tester.pump();

    expect(find.text('近くの寄り道 1 件'), findsOneWidget);
    expect(find.text('近い公園'), findsWidgets);
  });

  testWidgets('検索して 0 件なら、その旨を出す', (tester) async {
    _phoneSize(tester);
    await tester.pumpWidget(_app(() async => const []));
    await tester.pump();

    expect(find.text('近くの寄り道 0 件'), findsOneWidget);
    expect(find.textContaining('提案できるスポットがありません'), findsOneWidget);
  });
}
