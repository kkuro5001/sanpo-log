import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../location/location_providers.dart';
import 'spot.dart';
import 'spot_repository.dart';
import 'survey_area.dart';

/// 選択中のエリアに対応するリポジトリ。
/// エリアを切り替えると再生成され、allSpotsProvider が読み直される。
final spotRepositoryProvider = Provider<SpotRepository>(
  (ref) =>
      AssetSpotRepository(assetPath: ref.watch(selectedAreaProvider).assetPath),
);

/// アセットに入っている全スポット。
final allSpotsProvider = FutureProvider<List<Spot>>(
  (ref) => ref.watch(spotRepositoryProvider).fetchAll(),
);

/// 表示するカテゴリ。初期状態は全部 ON。
///
/// 「喫茶を消したら何が残るか」のように、構成を目で確かめるための絞り込み。
class VisibleCategories extends Notifier<Set<SpotCategory>> {
  @override
  Set<SpotCategory> build() => SpotCategory.values.toSet();

  void toggle(SpotCategory category) {
    state = {
      for (final c in SpotCategory.values)
        if (c == category ? !state.contains(c) : state.contains(c)) c,
    };
  }

  void showAll() => state = SpotCategory.values.toSet();
}

final visibleCategoriesProvider =
    NotifierProvider<VisibleCategories, Set<SpotCategory>>(
      VisibleCategories.new,
    );

/// 提案する半径(m)。徒歩で寄り道できる距離を想定している。
class SearchRadius extends Notifier<double> {
  @override
  double build() => 500;

  void update(double meters) => state = meters;
}

final searchRadiusProvider = NotifierProvider<SearchRadius, double>(
  SearchRadius.new,
);

/// 距離つきのスポット。提案一覧で「150m先」のように出すために持たせる。
class NearbySpot {
  const NearbySpot(this.spot, this.distanceMeters);

  final Spot spot;
  final double distanceMeters;
}

const _distance = Distance();

/// 地図の中心から半径内にあるスポットを、近い順に返す。
///
/// 本番では PostGIS 側で絞るが、ここでは件数が少ないので端末側で計算している。
final nearbySpotsProvider = Provider<List<NearbySpot>>((ref) {
  final spots = ref.watch(allSpotsProvider).value ?? const <Spot>[];
  final center = ref.watch(mapCenterProvider);
  final radius = ref.watch(searchRadiusProvider);
  final visible = ref.watch(visibleCategoriesProvider);

  final result = <NearbySpot>[];
  for (final spot in spots) {
    if (!visible.contains(spot.category)) continue;
    final d = _distance.as(LengthUnit.Meter, center, spot.position);
    if (d <= radius) {
      result.add(NearbySpot(spot, d));
    }
  }
  result.sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));
  return result;
});

/// 半径内のカテゴリ別件数。表示フィルタは無視する。
///
/// フィルタで消したカテゴリの件数もチップに出し続けたいため、
/// nearbySpotsProvider とは別に数えている。
final categoryCountsProvider = Provider<Map<SpotCategory, int>>((ref) {
  final spots = ref.watch(allSpotsProvider).value ?? const <Spot>[];
  final center = ref.watch(mapCenterProvider);
  final radius = ref.watch(searchRadiusProvider);

  final counts = <SpotCategory, int>{};
  for (final spot in spots) {
    if (_distance.as(LengthUnit.Meter, center, spot.position) <= radius) {
      counts.update(spot.category, (v) => v + 1, ifAbsent: () => 1);
    }
  }
  return counts;
});
