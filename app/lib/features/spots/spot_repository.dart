import 'dart:math' as math;

import 'package:drift/drift.dart';
import 'package:latlong2/latlong.dart';

import '../../core/database/app_database.dart';
import 'spot.dart';

/// スポットの取得元。画面側はこのインターフェース越しにしか触らない。
abstract class SpotRepository {
  /// [center] から [radiusMeters] 以内にありうるスポットの候補。
  ///
  /// 半径を囲む四角形で絞った結果なので、四隅には半径外のものも混ざる。
  /// 正確な距離での判定は呼び出し側で行う。
  Future<List<Spot>> fetchAround(LatLng center, double radiusMeters);

  /// スポットを保存する。同じ ID があれば上書きする。
  Future<void> upsertAll(List<Spot> spots);
}

/// 端末内の SQLite(drift)を読む実装。
///
/// 緯度・経度のインデックスで四角形に絞り、件数を数百件程度に抑えてから
/// 端末側で距離を計算する。PostGIS の ST_DWithin の代わりをする部分。
class LocalSpotRepository implements SpotRepository {
  const LocalSpotRepository(this._db);

  final AppDatabase _db;

  /// 緯度 1 度あたりの距離(m)。経度方向は緯度に応じて縮む。
  static const _metersPerDegree = 111320.0;

  @override
  Future<List<Spot>> fetchAround(LatLng center, double radiusMeters) async {
    final dLat = radiusMeters / _metersPerDegree;
    final dLon =
        radiusMeters /
        (_metersPerDegree * math.cos(center.latitude * math.pi / 180));

    final query = _db.select(_db.spots)
      ..where(
        (s) =>
            s.lat.isBetweenValues(
              center.latitude - dLat,
              center.latitude + dLat,
            ) &
            s.lon.isBetweenValues(
              center.longitude - dLon,
              center.longitude + dLon,
            ),
      );
    final rows = await query.get();
    return rows.map(_toSpot).toList(growable: false);
  }

  @override
  Future<void> upsertAll(List<Spot> spots) {
    return _db.batch((b) {
      b.insertAllOnConflictUpdate(_db.spots, [
        for (final s in spots)
          SpotsCompanion.insert(
            id: s.id,
            name: s.name,
            category: s.category,
            lat: s.position.latitude,
            lon: s.position.longitude,
            isChain: Value(s.isChain),
            tags: Value(s.tags),
          ),
      ]);
    });
  }

  static Spot _toSpot(SpotRow row) => Spot(
    id: row.id,
    name: row.name,
    category: row.category,
    position: LatLng(row.lat, row.lon),
    isChain: row.isChain,
    tags: row.tags,
  );
}
