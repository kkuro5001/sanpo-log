// ホーム画面(HomeMapScreen)の表示状態のテスト。
//
// 提案一覧シートが「検索中」「0 件」「結果あり」を見分けられる表示になっているかと、
// スポットの詳細の「行った」ボタン・「行ったことがない所だけ」の絞り込み・
// 地図の「おすすめ 1 つ」「向いている方向だけ」ボタンを確かめる。
// 検索結果(spotsInRadiusProvider)・現在地・「行った」の記録は差し替えるため、
// DB や API・位置情報は使わない。
// 地図タイルは読み込みに失敗するが、テストの判定には影響しない。
//
//   flutter test test/home_map_screen_test.dart

import 'dart:async';

import 'package:app/core/map/sanpo_map.dart';
import 'package:app/features/home/home_map_screen.dart';
import 'package:app/features/location/location_providers.dart';
import 'package:app/features/spots/facing.dart';
import 'package:app/features/spots/spot.dart';
import 'package:app/features/spots/spot_providers.dart';
import 'package:app/features/spots/visited_spot_repository.dart';
import 'package:app/features/tracks/track_recorder.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

/// DB の代わりに、メモリに「行った」を持つ。
class _FakeVisitedSpots implements VisitedSpotRepository {
  final ids = <String>{};
  final _changes = StreamController<Set<String>>.broadcast();

  @override
  Stream<Set<String>> watchIds() async* {
    yield {...ids};
    yield* _changes.stream;
  }

  @override
  Future<void> markVisited(String spotId, {DateTime? at}) async {
    ids.add(spotId);
    _changes.add({...ids});
  }

  @override
  Future<void> unmark(String spotId) async {
    ids.remove(spotId);
    _changes.add({...ids});
  }
}

Widget _app(
  Future<List<NearbySpot>> Function() search, {
  VisitedSpotRepository? visited,
  double? heading,
}) => ProviderScope(
  overrides: [
    // コンパスは使わない。[heading] を向いている(null なら向きがわからない端末)
    headingProvider.overrideWith((ref) => Stream.value(heading)),
    visitedSpotRepositoryProvider.overrideWithValue(
      visited ?? _FakeVisitedSpots(),
    ),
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

  const park = NearbySpot(
    Spot(
      id: 'n1',
      name: '近い公園',
      category: SpotCategory.park,
      position: LatLng(34.7820, 135.4694),
    ),
    33,
  );
  const cafe = NearbySpot(
    Spot(
      id: 'n2',
      name: '近い喫茶',
      category: SpotCategory.cafe,
      position: LatLng(34.7819, 135.4695),
    ),
    40,
  );

  testWidgets('詳細の「行った」で記録し、もう一度押すと取り消す', (tester) async {
    _phoneSize(tester);
    final visited = _FakeVisitedSpots();
    await tester.pumpWidget(_app(() async => const [park], visited: visited));
    await tester.pump();

    await tester.tap(find.widgetWithText(ListTile, '近い公園'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '行った'));
    await tester.pump();

    expect(visited.ids, {'n1'});
    expect(find.text('「行った」を取り消す'), findsOneWidget);

    await tester.tap(find.text('「行った」を取り消す'));
    await tester.pump();

    expect(visited.ids, isEmpty);
    expect(find.widgetWithText(FilledButton, '行った'), findsOneWidget);
  });

  testWidgets('「行ったことがない所だけ」を押すと、行った所が一覧から消える', (tester) async {
    _phoneSize(tester);
    final visited = _FakeVisitedSpots()..ids.add('n2');
    await tester.pumpWidget(
      _app(() async => const [park, cafe], visited: visited),
    );
    await tester.pump();

    expect(find.text('近くの寄り道 2 件'), findsOneWidget);
    expect(find.text('喫茶 ・ 行った'), findsOneWidget);

    await tester.tap(find.text('行ったことがない所だけ'));
    await tester.pump();

    expect(find.text('近くの寄り道 1 件'), findsOneWidget);
    expect(find.widgetWithText(ListTile, '近い喫茶'), findsNothing);
    expect(find.widgetWithText(ListTile, '近い公園'), findsOneWidget);
  });

  testWidgets('ステータスバーの余白があっても、一覧は絞り込みのすぐ下から始まる', (tester) async {
    _phoneSize(tester);
    // Pixel 9a のステータスバー相当の余白
    tester.view.padding = const FakeViewPadding(top: 150);
    await tester.pumpWidget(_app(() async => const [park]));
    await tester.pump();

    final tile = find.widgetWithText(ListTile, '近い公園');
    final list = find.ancestor(of: tile, matching: find.byType(ListView));
    expect(tester.getTopLeft(tile).dy, tester.getTopLeft(list).dy);
  });

  /// 一覧に出ているスポットの名前。
  List<String> listedNames(WidgetTester tester) => [
    for (final tile in tester.widgetList<ListTile>(find.byType(ListTile)))
      if (tile.title case Text(:final data?)) data,
  ];

  /// 開いている詳細(ボトムシート)を閉じる。
  Future<void> closeDetail(WidgetTester tester) async {
    Navigator.of(tester.element(find.byType(BottomSheet))).pop();
    await tester.pumpAndSettle();
  }

  testWidgets('「おすすめ 1 つ」をオンにすると 1 つだけになり、オフで全部に戻る', (tester) async {
    _phoneSize(tester);
    await tester.pumpWidget(_app(() async => const [park, cafe]));
    await tester.pump();
    expect(listedNames(tester), hasLength(2));

    await tester.tap(find.byTooltip('おすすめを 1 つだけ出す'));
    await tester.pumpAndSettle();

    // 詳細が開き、その上に「おすすめの寄り道」と出る
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('おすすめの寄り道'),
      ),
      findsOneWidget,
    );
    await closeDetail(tester);

    final first = listedNames(tester);
    expect(first, hasLength(1));
    expect(find.text('近くの寄り道 2 件'), findsNothing);

    // 一覧の見出しの「別の場所にする」で、別のスポットになる
    await tester.tap(find.text('別の場所にする'));
    await tester.pumpAndSettle();
    await closeDetail(tester);
    expect(listedNames(tester), hasLength(1));
    expect(listedNames(tester), isNot(first));

    await tester.tap(find.byTooltip('すべてのスポットに戻す'));
    await tester.pumpAndSettle();
    expect(listedNames(tester), hasLength(2));
    expect(find.text('近くの寄り道 2 件'), findsOneWidget);
  });

  testWidgets('選べるスポットがなければ、その旨を出してオフのままにする', (tester) async {
    _phoneSize(tester);
    await tester.pumpWidget(_app(() async => const []));
    await tester.pump();

    await tester.tap(find.byTooltip('おすすめを 1 つだけ出す'));
    await tester.pump();

    expect(find.textContaining('選べるスポットがありません'), findsOneWidget);
    expect(find.byTooltip('おすすめを 1 つだけ出す'), findsOneWidget);
  });

  testWidgets('「向いている方向だけ」をオンにすると、向いている方向のスポットだけになる', (tester) async {
    _phoneSize(tester);
    // 南を向いている。北に約 900m の古墳は外れ、約 24m の喫茶は近いので残る
    const far = NearbySpot(
      Spot(
        id: 'n3',
        name: '遠い古墳',
        category: SpotCategory.history,
        position: LatLng(34.7898, 135.4694),
      ),
      900,
    );
    await tester.pumpWidget(_app(() async => const [cafe, far], heading: 180));
    await tester.pump();
    expect(listedNames(tester), hasLength(2));

    await tester.tap(find.byTooltip('向いている方向だけ出す'));
    await tester.pumpAndSettle();

    expect(find.text('南の方向のスポットだけを出しています'), findsOneWidget);
    expect(listedNames(tester), ['近い喫茶']);

    await tester.tap(find.byTooltip('向いている方向だけ出すのをやめる'));
    await tester.pumpAndSettle();
    expect(listedNames(tester), hasLength(2));
  });

  testWidgets('向きがわからない端末では、知らせてオフに戻す', (tester) async {
    _phoneSize(tester);
    await tester.pumpWidget(_app(() async => const [park, cafe]));
    await tester.pump();

    await tester.tap(find.byTooltip('向いている方向だけ出す'));
    await tester.pumpAndSettle();

    expect(find.textContaining('この端末では向きがわからない'), findsOneWidget);
    expect(find.byTooltip('向いている方向だけ出す'), findsOneWidget);
    expect(listedNames(tester), hasLength(2));
  });

  testWidgets('地図のボタンは提案シートに重ならず、シートを引き出すと一緒に上がる', (tester) async {
    _phoneSize(tester);
    await tester.pumpWidget(_app(() async => const [park, cafe]));
    await tester.pump();

    // DraggableScrollableSheet 自体は画面いっぱいなので、見えている面(Material)の上端を見る
    final sheet = find
        .descendant(
          of: find.byType(DraggableScrollableSheet),
          matching: find.byType(Material),
        )
        .first;
    // いちばん下にあるのは記録の表示(このテストでは「記録を始める」)
    final lowest = find.text('記録を始める');
    expect(
      tester.getBottomLeft(lowest).dy,
      lessThanOrEqualTo(tester.getTopLeft(sheet).dy),
    );
    final before = tester.getTopLeft(find.byTooltip('現在地へ')).dy;

    // 一覧をつかんでシートを少し引き出す(半分より下まで)
    await tester.drag(
      find.widgetWithText(ListTile, '近い公園'),
      const Offset(0, -150),
    );
    await tester.pumpAndSettle();

    expect(tester.getTopLeft(find.byTooltip('現在地へ')).dy, lessThan(before));
    expect(
      tester.getBottomLeft(lowest).dy,
      lessThanOrEqualTo(tester.getTopLeft(sheet).dy),
    );
  });
}
