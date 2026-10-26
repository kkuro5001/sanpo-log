import 'package:app/core/database/app_database.dart';
import 'package:app/features/location/location_providers.dart';
import 'package:app/features/spots/spot.dart';
import 'package:app/features/spots/spot_providers.dart';
import 'package:app/features/spots/survey_area.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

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

ProviderContainer _container({LocationState? location}) {
  final db = AppDatabase(NativeDatabase.memory());
  final container = ProviderContainer(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      // アセットの代わりにテストデータを取り込む
      spotSyncProvider.overrideWith(
        (ref) => ref.read(spotRepositoryProvider).upsertAll(_spots),
      ),
      // geolocator はテスト環境で動かないため、現在地を固定値に差し替える
      currentLocationProvider.overrideWith(
        (ref) async =>
            location ?? const LocationAvailable(LatLng(34.7817, 135.4694)),
      ),
    ],
  );
  addTearDown(() async {
    container.dispose();
    await db.close();
  });
  return container;
}

Future<ProviderContainer> _ready({LocationState? location}) async {
  final container = _container(location: location);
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

  test('現在地が調査範囲外ならエリア中心を地図の中心にする', () async {
    // 梅田(選択中の豊中から約 10km)に居る想定
    final container = await _ready(
      location: const LocationAvailable(LatLng(34.7025, 135.4959)),
    );

    expect(container.read(mapCenterProvider), SurveyArea.toyonaka.center);
    expect(container.read(isOutsideSurveyAreaProvider), isTrue);
  });

  test('現在地が取れない場合もエリア中心を使う', () async {
    final container = await _ready(location: const LocationUnavailable('テスト'));

    expect(container.read(mapCenterProvider), SurveyArea.toyonaka.center);
    expect(container.read(isOutsideSurveyAreaProvider), isFalse);
  });

  test('エリアを切り替えると地図の中心も移動する', () async {
    final container = await _ready(location: const LocationUnavailable('テスト'));

    container.read(selectedAreaProvider.notifier).select(SurveyArea.senri);

    expect(container.read(mapCenterProvider), SurveyArea.senri.center);
  });

  test('未知のカテゴリラベルは other に落ちる', () {
    expect(SpotCategory.fromLabel('存在しない分類'), SpotCategory.other);
    expect(SpotCategory.fromLabel('公園・庭園'), SpotCategory.park);
  });
}
