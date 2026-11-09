import 'package:drift/drift.dart';
import 'package:latlong2/latlong.dart';

import '../../core/database/app_database.dart';
import '../../core/geo/geohash.dart';
import 'spot.dart';

/// スポットの取得元。画面側はこのインターフェース越しにしか触らない。
abstract class SpotRepository {
  /// [center] から [radiusMeters] 以内にありうるスポットの候補。
  ///
  /// 半径を囲む四角形で絞った結果なので、四隅には半径外のものも混ざる。
  /// 正確な距離での判定は呼び出し側で行う。
  Future<List<Spot>> fetchAround(LatLng center, double radiusMeters);

  /// [cells] のうち、取得済みのマス目。
  Future<Set<String>> fetchedCells(Set<String> cells);

  /// マス目 [cell] のスポットを [spots] で丸ごと入れ替え、取得済みにする。
  ///
  /// サーバー側で消えたスポットを端末からも消すため、追記ではなく入れ替える。
  Future<void> replaceCell(String cell, List<Spot> spots);
}

/// 端末内の SQLite(drift)を読む実装。
///
/// 緯度・経度のインデックスで四角形に絞り、件数を数百件程度に抑えてから
/// 端末側で距離を計算する。PostGIS の ST_DWithin の代わりをする部分。
class LocalSpotRepository implements SpotRepository {
  const LocalSpotRepository(this._db);

  final AppDatabase _db;

  @override
  Future<List<Spot>> fetchAround(LatLng center, double radiusMeters) async {
    final (lat: dLat, lon: dLon) = radiusInDegrees(center, radiusMeters);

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
  Future<Set<String>> fetchedCells(Set<String> cells) async {
    final query = _db.select(_db.spotCells)
      ..where((c) => c.geohash.isIn(cells));
    final rows = await query.get();
    return {for (final r in rows) r.geohash};
  }

  @override
  Future<void> replaceCell(String cell, List<Spot> spots) {
    return _db.transaction(() async {
      await (_db.delete(
        _db.spots,
      )..where((s) => s.geohash.like('$cell%'))).go();
      await _db.batch((b) {
        b.insertAllOnConflictUpdate(_db.spots, [
          for (final s in spots)
            SpotsCompanion.insert(
              id: s.id,
              name: s.name,
              category: s.category,
              lat: s.position.latitude,
              lon: s.position.longitude,
              geohash: encodeGeohash(s.position),
              isChain: Value(s.isChain),
              tags: Value(s.tags),
            ),
        ]);
        b.insertAllOnConflictUpdate(_db.spotCells, [
          SpotCellsCompanion.insert(geohash: cell, fetchedAt: DateTime.now()),
        ]);
      });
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
