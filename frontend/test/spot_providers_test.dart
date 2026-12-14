import 'package:app/core/database/app_database.dart';
import 'package:app/features/location/location_providers.dart';
import 'package:app/features/spots/facing.dart';
import 'package:app/features/spots/spot.dart';
import 'package:app/features/spots/spot_providers.dart';
import 'package:app/features/spots/visited_spot_repository.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'helpers/fake_spot_source.dart';

/// 豊中駅を基準に、距離とカテゴリの違うスポットを並べたテストデータ。
const _spots = [
  // 駅のすぐ近く(約 100m 以内)
  Spot(
    id: 'n1',
    name: '近い公園',
    category: SpotCategory.park,
    position: LatLng(34.7820, 135.4694),
  ),
  Spot(
    id: 'n2',
    name: '近い喫茶',
    category: SpotCategory.cafe,
    position: LatLng(34.7819, 135.4695),
  ),
  // 約 900m 北
  Spot(
    id: 'n3',
    name: '遠い古墳',
    category: SpotCategory.history,
    position: LatLng(34.7898, 135.4694),
  ),
  // 北東に緯度・経度とも約 400m ずつ。半径 500m の四角形には入るが円には入らない
  Spot(
    id: 'n4',
    name: '四隅の碑',
    category: SpotCategory.history,
    position: LatLng(34.7853, 135.4738),
  ),
];

ProviderContainer _container({LocationState? location, double? heading}) {
  final db = AppDatabase(NativeDatabase.memory());
  final container = ProviderContainer(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      // アセットの代わりにテストデータを配る
      spotSourceProvider.overrideWithValue(FakeSpotSource(_spots)),
      // geolocator はテスト環境で動かないため、現在地を固定値に差し替える
      currentLocationProvider.overrideWith(
        (ref) async =>
            location ?? const LocationAvailable(LatLng(34.7817, 135.4694)),
      ),
      // コンパスと実際の現在地も固定する(豊中駅で [heading] を向いている)
      headingProvider.overrideWith((ref) => Stream.value(heading)),
      facingOriginProvider.overrideWithValue(const LatLng(34.7817, 135.4694)),
    ],
  );
  addTearDown(() async {
    container.dispose();
    await db.close();
  });
  return container;
}

Future<ProviderContainer> _ready({
  LocationState? location,
  double? heading,
}) async {
  final container = _container(location: location, heading: heading);
  await container.read(currentLocationProvider.future);
  await container.read(spotsInRadiusProvider.future);
  return container;
}

void main() {
  test('半径内のスポットだけを近い順に返す', () async {
    final container = await _ready();

    final nearby = container.read(nearbySpotsProvider);

    expect(nearby.map((n) => n.spot.name), ['近い喫茶', '近い公園']);
    expect(nearby.first.distanceMeters, lessThan(100));
  });

  test('半径を広げると遠いスポットも含まれる', () async {
    final container = await _ready();

    container.read(searchRadiusProvider.notifier).update(1500);
    await container.read(spotsInRadiusProvider.future);

    expect(
      container.read(nearbySpotsProvider).map((n) => n.spot.name),
      containsAll(['近い公園', '遠い古墳']),
    );
  });

  test('四角形の四隅にあっても半径外なら除く', () async {
    final container = await _ready();

    expect(
      container.read(nearbySpotsProvider).map((n) => n.spot.name),
      isNot(contains('四隅の碑')),
    );
  });

  test('カテゴリを外すとそのスポットは提案から消える', () async {
    final container = await _ready();

    container
        .read(visibleCategoriesProvider.notifier)
        .toggle(SpotCategory.cafe);

    expect(container.read(nearbySpotsProvider).map((n) => n.spot.name), [
      '近い公園',
    ]);
  });

  test('カテゴリ別件数は表示フィルタの影響を受けない', () async {
    final container = await _ready();

    container
        .read(visibleCategoriesProvider.notifier)
        .toggle(SpotCategory.cafe);

    final counts = container.read(categoryCountsProvider);
    expect(counts[SpotCategory.cafe], 1);
    expect(counts[SpotCategory.park], 1);
  });

  /// 「行った」を付けて、記録の読み込み(stream)が反映されるまで待つ。
  Future<void> markVisited(ProviderContainer container, String spotId) async {
    final sub = container.listen(visitedSpotIdsProvider, (_, _) {});
    addTearDown(sub.close);
    await container.read(visitedSpotRepositoryProvider).markVisited(spotId);
    while (!(container.read(visitedSpotIdsProvider).value?.contains(spotId) ??
        false)) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  test('「行ったことがない所だけ」をオンにすると、行ったスポットは提案から消える', () async {
    final container = await _ready();
    await markVisited(container, 'n2');

    // オフのうちは、行ったスポットも出す
    expect(container.read(nearbySpotsProvider).map((n) => n.spot.name), [
      '近い喫茶',
      '近い公園',
    ]);

    container.read(hideVisitedProvider.notifier).toggle();

    expect(container.read(nearbySpotsProvider).map((n) => n.spot.name), [
      '近い公園',
    ]);
    // カテゴリ別件数も、行ったスポットを数えない
    final counts = container.read(categoryCountsProvider);
    expect(counts[SpotCategory.cafe], isNull);
    expect(counts[SpotCategory.park], 1);
  });

  test('「行った」を取り消すと、また提案に出る', () async {
    final container = await _ready();
    await markVisited(container, 'n2');
    container.read(hideVisitedProvider.notifier).toggle();

    await container.read(visitedSpotRepositoryProvider).unmark('n2');
    while (container.read(visitedSpotIdsProvider).value?.contains('n2') ??
        true) {
      await Future<void>.delayed(Duration.zero);
    }

    expect(container.read(nearbySpotsProvider).map((n) => n.spot.name), [
      '近い喫茶',
      '近い公園',
    ]);
  });

  test('もう一度「行った」にしても、最初に付けた日時を残す', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repository = VisitedSpotRepository(db);

    await repository.markVisited('n1', at: DateTime(2026, 12, 1));
    await repository.markVisited('n1', at: DateTime(2026, 12, 14));

    final rows = await db.select(db.visitedSpots).get();
    expect(rows.single.visitedAt, DateTime(2026, 12, 1));
  });

  /// 「向いている方向だけ」をオンにして、向きが読めるまで待つ。
  Future<void> faceOn(ProviderContainer container) async {
    container.read(facingOnlyProvider.notifier).toggle();
    final sub = container.listen(activeHeadingProvider, (_, _) {});
    addTearDown(sub.close);
    await container.read(headingProvider.future);
  }

  test('「向いている方向だけ」をオンにすると、向いている方向のスポットだけを出す', () async {
    final container = await _ready(heading: 180); // 南を向いている
    container.read(searchRadiusProvider.notifier).update(1500);
    await container.read(spotsInRadiusProvider.future);

    // オフのうちは向きに関係なく出す
    expect(
      container.read(nearbySpotsProvider).map((n) => n.spot.name),
      containsAll(['近い公園', '遠い古墳']),
    );

    await faceOn(container);

    // 北にある公園(約 33m)と古墳(約 900m)は消え、すぐ近く(30m 未満)の喫茶は残る
    expect(container.read(nearbySpotsProvider).map((n) => n.spot.name), [
      '近い喫茶',
    ]);
    expect(
      container.read(categoryCountsProvider)[SpotCategory.history],
      isNull,
    );
  });

  test('北を向けば、北のスポットが出る', () async {
    final container = await _ready(heading: 0);
    container.read(searchRadiusProvider.notifier).update(1500);
    await container.read(spotsInRadiusProvider.future);
    await faceOn(container);

    expect(
      container.read(nearbySpotsProvider).map((n) => n.spot.name),
      containsAll(['近い公園', '遠い古墳']),
    );
  });

  test('向きがわからない端末では、オンにしても絞り込まない', () async {
    final container = await _ready();
    await faceOn(container);

    expect(container.read(activeHeadingProvider), isNull);
    expect(container.read(nearbySpotsProvider).map((n) => n.spot.name), [
      '近い喫茶',
      '近い公園',
    ]);
  });

  test('「おすすめ 1 つ」は、出しているスポットから 1 つ選んで、それだけを出す', () async {
    final container = await _ready();
    final recommendation = container.read(recommendationProvider.notifier);

    expect(recommendation.start(), isTrue);
    final picked = container.read(recommendationProvider)!;
    expect(['近い喫茶', '近い公園'], contains(picked.spot.name));
    expect(container.read(shownSpotsProvider).single.spot.id, picked.spot.id);

    // 別の場所にすると、もう一方になる
    expect(recommendation.pickAnother(), isTrue);
    expect(
      container.read(shownSpotsProvider).single.spot.id,
      isNot(picked.spot.id),
    );

    recommendation.stop();
    expect(container.read(shownSpotsProvider), hasLength(2));
  });

  test('「おすすめ 1 つ」は絞り込みを通ったものから選ぶ', () async {
    final container = await _ready();
    container
        .read(visibleCategoriesProvider.notifier)
        .toggle(SpotCategory.cafe);

    for (var i = 0; i < 10; i++) {
      container.read(recommendationProvider.notifier).start();
      expect(container.read(recommendationProvider)!.spot.name, '近い公園');
    }
  });

  test('選べるスポットがなければ、オフのまま', () async {
    final container = await _ready();
    container.read(searchRadiusProvider.notifier).update(100);
    for (final c in SpotCategory.values) {
      container.read(visibleCategoriesProvider.notifier).toggle(c);
    }

    expect(container.read(recommendationProvider.notifier).start(), isFalse);
    expect(container.read(recommendationProvider), isNull);
  });

  test('どこにいても現在地をスポットを探す中心にする', () async {
    // 調査用アセットのない場所(東京駅)。API からそのマス目を取り込む
    const tokyo = LatLng(35.6812, 139.7671);
    final container = await _ready(location: const LocationAvailable(tokyo));

    expect(container.read(mapCenterProvider), tokyo);
  });

  test('現在地が取れない場合は既定の中心を使う', () async {
    final container = await _ready(location: const LocationUnavailable('テスト'));

    expect(container.read(mapCenterProvider), fallbackMapCenter);
  });

  test('未知のカテゴリラベルは other に落ちる', () {
    expect(SpotCategory.fromLabel('存在しない分類'), SpotCategory.other);
    expect(SpotCategory.fromLabel('公園・庭園'), SpotCategory.park);
  });
}
