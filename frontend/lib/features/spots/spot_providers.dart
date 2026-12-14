import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../../core/database/app_database.dart';
import '../../core/geo/geohash.dart';
import '../location/location_providers.dart';
import 'facing.dart';
import 'spot.dart';
import 'spot_repository.dart';
import 'spot_sync.dart';
import 'visited_spot_repository.dart';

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

final visitedSpotRepositoryProvider = Provider<VisitedSpotRepository>(
  (ref) => VisitedSpotRepository(ref.watch(appDatabaseProvider)),
);

/// 「行った」にしたスポットの ID(features.md 1-12)。
final visitedSpotIdsProvider = StreamProvider<Set<String>>(
  (ref) => ref.watch(visitedSpotRepositoryProvider).watchIds(),
);

/// 「行ったことがない所だけ」を出すか。初期状態はオフ(すべて出す)。
class HideVisited extends Notifier<bool> {
  @override
  bool build() => false;

  void toggle() => state = !state;
}

final hideVisitedProvider = NotifierProvider<HideVisited, bool>(
  HideVisited.new,
);

/// 「向いている方向だけ」を出すか(features.md 1-10)。初期状態はオフ(範囲内のすべてを出す)。
/// オンでも、向きがわからない(コンパスがない・Web)あいだは絞り込まない。
class FacingOnly extends Notifier<bool> {
  @override
  bool build() => false;

  void toggle() => state = !state;
}

final facingOnlyProvider = NotifierProvider<FacingOnly, bool>(FacingOnly.new);

/// 向きの絞り込みに使う、いま立っている場所。歩いて動いた分も反映するため、
/// わかれば実際の現在地を使い、わからなければ探す中心を使う。
final facingOriginProvider = Provider<LatLng>(
  (ref) =>
      ref.watch(livePositionProvider).value ?? ref.watch(mapCenterProvider),
);

/// 「向いている方向だけ」がオンで、向きがわかっているときの向き(度)。それ以外は null。
final activeHeadingProvider = Provider<double?>((ref) {
  if (!ref.watch(facingOnlyProvider)) return null;
  return ref.watch(headingProvider).value;
});

/// 「おすすめ 1 つ」で使う乱数。テストでは種を固定したものに差し替える。
final randomProvider = Provider<Random>((ref) => Random());

/// 提案に出しているスポットから、ランダムに 1 つ選ぶ(features.md 1-11、ADR 0042)。
/// 出しているものがなければ null。2 つ以上あれば、[except] と同じものは選ばない
/// (「ほかの場所にする」で同じ所が続かないように)。
NearbySpot? pickRandomSpot(
  List<NearbySpot> shown,
  Random random, {
  String? except,
}) {
  final pool = shown.length > 1
      ? [
          for (final n in shown)
            if (n.spot.id != except) n,
        ]
      : shown;
  if (pool.isEmpty) return null;
  return pool[random.nextInt(pool.length)];
}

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

/// 半径内のスポットから、「行ったことがない所だけ」と「向いている方向だけ」の
/// 絞り込みを掛けたもの。カテゴリの絞り込みはまだ掛けない。
final _candidateSpotsProvider = Provider<List<NearbySpot>>((ref) {
  final inRadius = ref.watch(spotsInRadiusProvider).value ?? const [];
  final visited = ref.watch(hideVisitedProvider)
      ? ref.watch(visitedSpotIdsProvider).value ?? const <String>{}
      : const <String>{};
  final heading = ref.watch(activeHeadingProvider);
  final origin = heading == null ? null : ref.watch(facingOriginProvider);
  return [
    for (final n in inRadius)
      if (!visited.contains(n.spot.id) &&
          (heading == null ||
              isInFacingDirection(origin!, n.spot.position, heading)))
        n,
  ];
});

/// 提案に出すスポット。半径内のうち、表示中のカテゴリだけ。
/// 「行ったことがない所だけ」「向いている方向だけ」がオンなら、それにも合うものだけ。
///
/// 半径を動かしている間は直前の結果を出し続け、検索が終わったら差し替わる。
final nearbySpotsProvider = Provider<List<NearbySpot>>((ref) {
  final candidates = ref.watch(_candidateSpotsProvider);
  final visible = ref.watch(visibleCategoriesProvider);
  return [
    for (final n in candidates)
      if (visible.contains(n.spot.category)) n,
  ];
});

/// 半径内のカテゴリ別件数。カテゴリの表示フィルタは無視する。
///
/// フィルタで消したカテゴリの件数もチップに出し続けたいため、
/// nearbySpotsProvider ではなくカテゴリで絞り込む前の結果から数えている。
/// 「行ったことがない所だけ」「向いている方向だけ」の絞り込みは掛けて数える。
final categoryCountsProvider = Provider<Map<SpotCategory, int>>((ref) {
  final candidates = ref.watch(_candidateSpotsProvider);
  final counts = <SpotCategory, int>{};
  for (final n in candidates) {
    counts.update(n.spot.category, (v) => v + 1, ifAbsent: () => 1);
  }
  return counts;
});

/// 「おすすめ 1 つ」(features.md 1-11)。オンのあいだ選んだスポットを持ち、オフなら null。
///
/// オンにすると、そのときの提案(半径・すべての絞り込みを通ったもの)から 1 つ選ぶ。
/// 選んだあとは、向きや絞り込みが変わっても選び直さない(向きの揺れで勝手に変わらないように)。
/// 選び直すのは「別の場所にする」([pickAnother])を押したときだけ。
class Recommendation extends Notifier<NearbySpot?> {
  @override
  NearbySpot? build() => null;

  /// オンにして 1 つ選ぶ。選べるものがなければオフのままにして false を返す。
  bool start() => _pick(except: null);

  /// 別の 1 つを選び直す(2 つ以上あれば今のものは選ばない)。選べなければ今のまま。
  bool pickAnother() => _pick(except: state?.spot.id);

  /// オフにして、すべてのスポットを出す表示に戻す。
  void stop() => state = null;

  bool _pick({required String? except}) {
    final picked = pickRandomSpot(
      ref.read(nearbySpotsProvider),
      ref.read(randomProvider),
      except: except,
    );
    if (picked == null) return false;
    state = picked;
    return true;
  }
}

final recommendationProvider = NotifierProvider<Recommendation, NearbySpot?>(
  Recommendation.new,
);

/// 地図と一覧に実際に出すスポット。「おすすめ 1 つ」がオンならその 1 つだけ、
/// オフなら [nearbySpotsProvider] のすべて。
final shownSpotsProvider = Provider<List<NearbySpot>>((ref) {
  final recommended = ref.watch(recommendationProvider);
  if (recommended != null) return [recommended];
  return ref.watch(nearbySpotsProvider);
});
