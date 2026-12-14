// 地図の画面(HomeMapScreen)での現在地と位置情報の権限の扱いのテスト。
//
// 現在地を使えないときに原因に合ったボタン(許可する・設定を開く・もう一度)が出ること、
// 「許可する」で権限の確認からやり直すこと、調査用アセットのない場所でも現在地マーカーが
// 実際の現在地に出ることを確かめる。現在地(currentLocationProvider / livePositionProvider)と
// 検索結果は差し替えるため、端末の権限・GPS・DB は使わない。
//
//   flutter test test/location_on_map_test.dart

import 'package:app/core/map/sanpo_map.dart';
import 'package:app/features/home/home_map_screen.dart';
import 'package:app/features/location/location_providers.dart';
import 'package:app/features/spots/spot_providers.dart';
import 'package:app/features/tracks/track_recorder.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

/// 調査用アセット(梅田・豊中・千里中央)から遠い場所(東京駅)。
const _tokyo = LatLng(35.6812, 139.7671);

void _phoneSize(WidgetTester tester) {
  tester.view.physicalSize = const Size(420, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// [location] を返す地図の画面。currentLocationProvider が呼ばれた回数を [calls] に数える。
Widget _app(LocationState location, {List<int>? calls, LatLng? live}) =>
    ProviderScope(
      overrides: [
        // 地図は OSM で描く(Google マップはテストの中では描けない)
        mapRendererProvider.overrideWithValue(MapRenderer.osm),
        // 記録は自動で始めない(端末の GPS と DB を使わない)
        autoStartRecordingProvider.overrideWithValue(false),
        currentLocationProvider.overrideWith((ref) async {
          calls?.add(1);
          return location;
        }),
        livePositionProvider.overrideWith(
          (ref) => live == null ? const Stream.empty() : Stream.value(live),
        ),
        spotsInRadiusProvider.overrideWith((ref) async => const []),
        // 「行った」の記録は DB を使わず、空にする
        visitedSpotIdsProvider.overrideWith((ref) => Stream.value(const {})),
      ],
      child: const MaterialApp(home: HomeMapScreen()),
    );

void main() {
  testWidgets('許可ダイアログで拒否されたら「許可する」を出し、押すと確認をやり直す', (tester) async {
    _phoneSize(tester);
    final calls = <int>[];
    await tester.pumpWidget(
      _app(
        const LocationUnavailable(
          '位置情報の利用が許可されていません',
          problem: LocationProblem.denied,
        ),
        calls: calls,
      ),
    );
    await tester.pump();

    expect(find.text('位置情報の利用が許可されていません'), findsOneWidget);
    expect(calls, hasLength(1));

    await tester.tap(find.widgetWithText(TextButton, '許可する'));
    await tester.pump();
    await tester.pump();

    // 権限の確認(= OS の許可ダイアログ)からやり直している
    expect(calls, hasLength(2));
  });

  testWidgets('設定で拒否されているときは「設定を開く」を出す', (tester) async {
    _phoneSize(tester);
    await tester.pumpWidget(
      _app(
        const LocationUnavailable(
          '位置情報が端末の設定で拒否されています',
          problem: LocationProblem.deniedForever,
        ),
      ),
    );
    await tester.pump();

    expect(find.widgetWithText(TextButton, '設定を開く'), findsOneWidget);
    expect(find.widgetWithText(TextButton, '許可する'), findsNothing);
  });

  testWidgets('測位に失敗したときは「もう一度」を出す', (tester) async {
    _phoneSize(tester);
    await tester.pumpWidget(_app(const LocationUnavailable('現在地を取得できませんでした')));
    await tester.pump();

    expect(find.widgetWithText(TextButton, 'もう一度'), findsOneWidget);
  });

  testWidgets('調査用アセットのない場所でも、現在地マーカーは実際の現在地に出す', (tester) async {
    _phoneSize(tester);
    await tester.pumpWidget(
      _app(const LocationAvailable(_tokyo), live: _tokyo),
    );
    await tester.pump();
    await tester.pump();

    final markers = tester
        .widgetList<MarkerLayer>(find.byType(MarkerLayer))
        .expand((layer) => layer.markers);
    expect(markers.map((m) => m.point), contains(_tokyo));
    // 調査エリアはなくしたので、範囲外の注意書きも出さない
    expect(find.textContaining('調査範囲外'), findsNothing);
    expect(find.textContaining('位置情報'), findsNothing);
  });

  testWidgets('現在地がわからないうちは、現在地マーカーを出さない', (tester) async {
    _phoneSize(tester);
    await tester.pumpWidget(
      _app(
        const LocationUnavailable(
          '位置情報の利用が許可されていません',
          problem: LocationProblem.denied,
        ),
      ),
    );
    await tester.pump();

    final markers = tester
        .widgetList<MarkerLayer>(find.byType(MarkerLayer))
        .expand((layer) => layer.markers);
    // スポットは 0 件なので、マーカーが 1 つもなければ現在地マーカーも出ていない
    expect(markers, isEmpty);
  });
}
