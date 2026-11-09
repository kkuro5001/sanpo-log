import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../../core/database/app_database.dart';
import '../../core/geo/geohash.dart';
import '../location/location_providers.dart';
import 'spot.dart';
import 'spot_repository.dart';
import 'spot_sync.dart';

final spotRepositoryProvider = Provider<SpotRepository>(
  (ref) => LocalSpotRepository(ref.watch(appDatabaseProvider)),
);

/// API の接続先。起動時に指定する。
///   flutter run --dart-define=SANPO_API_BASE_URL=http://localhost:8081
/// 指定がなければ API を使わず、同梱アセットから取り込む。
const _apiBaseUrl = String.fromEnvironment('SANPO_API_BASE_URL');

final httpClientProvider = Provider<http.Client>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return client;
});

/// マス目単位のスポットの配信元。
final spotSourceProvider = Provider<SpotSource>((ref) {
  if (_apiBaseUrl.isEmpty) return AssetSpotSource();
  return ApiSpotSource(
    baseUrl: Uri.parse(_apiBaseUrl),
    client: ref.watch(httpClientProvider),
  );
});

final spotSyncProvider = Provider<SpotSync>(
  (ref) => SpotSync(
    ref.watch(spotRepositoryProvider),
    ref.watch(spotSourceProvider),
  ),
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

/// 地図の中心から半径内にあるスポットを、近い順に返す。表示フィルタは無視する。
///
/// 半径に掛かるマス目のうち未取得のものを取り込んでから、端末内 DB を検索する。
/// 一度取り込んだマス目は再取得しないため、電波がなくても動く。
final spotsInRadiusProvider = FutureProvider<List<NearbySpot>>((ref) async {
  final center = ref.watch(mapCenterProvider);
  final radius = ref.watch(searchRadiusProvider);
  await ref
      .watch(spotSyncProvider)
      .ensureCells(geohashesCovering(center, radius));

  final candidates = await ref
      .watch(spotRepositoryProvider)
      .fetchAround(center, radius);

  // 候補は四角形で絞っただけなので、四隅の半径外を落とす
  final result = <NearbySpot>[];
  for (final spot in candidates) {
    final d = _distance.as(LengthUnit.Meter, center, spot.position);
    if (d <= radius) {
      result.add(NearbySpot(spot, d));
    }
  }
  result.sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));
  return result;
});

/// 提案に出すスポット。半径内のうち、表示中のカテゴリだけ。
///
/// 半径を動かしている間は直前の結果を出し続け、検索が終わったら差し替わる。
final nearbySpotsProvider = Provider<List<NearbySpot>>((ref) {
  final inRadius = ref.watch(spotsInRadiusProvider).value ?? const [];
  final visible = ref.watch(visibleCategoriesProvider);
  return [
    for (final n in inRadius)
      if (visible.contains(n.spot.category)) n,
  ];
});

/// 半径内のカテゴリ別件数。表示フィルタは無視する。
///
/// フィルタで消したカテゴリの件数もチップに出し続けたいため、
/// nearbySpotsProvider ではなく絞り込み前の結果から数えている。
final categoryCountsProvider = Provider<Map<SpotCategory, int>>((ref) {
  final inRadius = ref.watch(spotsInRadiusProvider).value ?? const [];
  final counts = <SpotCategory, int>{};
  for (final n in inRadius) {
    counts.update(n.spot.category, (v) => v + 1, ifAbsent: () => 1);
  }
  return counts;
});
