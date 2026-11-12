/// 軌跡の保存先。端末内 DB(drift)の `tracks` / `track_points` を読み書きする。
///
/// 記録の流れは [TrackRepository.startTrack] → [TrackRepository.addPoint](測位のたび)
/// → [TrackRepository.finishTrack]。点は 1 件ずつすぐに書き込むので、途中でアプリが
/// 落ちても、それまでの点は残る。終えられなかった記録は [TrackRepository.closeUnfinished] で閉じる。
/// 履歴の削除(features.md 4-3)は [TrackRepository.deleteTrack]。
///
/// 画面・記録処理(track_recorder.dart)からはインターフェース越しに使う。
library;

import 'dart:math';

import 'package:drift/drift.dart';
import 'package:latlong2/latlong.dart';

import '../../core/database/app_database.dart';
import 'track.dart';
import 'track_cleaner.dart';

abstract class TrackRepository {
  /// 新しい軌跡を作り、その ID を返す。
  Future<String> startTrack({
    required TrackSource source,
    required DateTime startedAt,
  });

  /// 軌跡 [trackId] に点を 1 件足す。
  Future<void> addPoint(String trackId, TrackPoint point);

  /// 軌跡 [trackId] を [endedAt] で終える。すでに終えていれば何もしない
  /// (画面と記録用の裏の処理の両方から呼ばれても、最初の終了日時を残す)。
  Future<void> finishTrack(String trackId, DateTime endedAt);

  /// 軌跡 [trackId]。なければ null。
  Future<Track?> fetchTrack(String trackId);

  /// 軌跡 [trackId] の点の数。
  Future<int> countPoints(String trackId);

  /// 終えられていない軌跡(アプリが記録中に落ちたもの)を閉じ、閉じた件数を返す。
  ///
  /// 終了日時は最後の点の測位日時にする。点が 1 件もなければ開始日時にする。
  Future<int> closeUnfinished();

  /// 軌跡の一覧。新しい順。
  Future<List<Track>> fetchTracks();

  /// 軌跡 [trackId] の点。測位した順。
  Future<List<TrackPoint>> fetchPoints(String trackId);

  /// 軌跡ごとのまとめ(点の数・距離)。新しい順。振り返りの一覧に使う。
  Future<List<TrackSummary>> fetchSummaries();

  /// [from] 以上 [to] 未満に測位した点を、軌跡ごとに分けて返す。軌跡は古い順、点は測位した順。
  ///
  /// 振り返りで、日付と時間の範囲から軌跡を描くために使う。散歩 1 回(軌跡の ID)ではなく
  /// 時刻で引くので、記録の始め方(ボタンか一日単位の自動か)が変わってもそのまま使える。
  Future<Map<String, List<TrackPoint>>> fetchPointsBetween(
    DateTime from,
    DateTime to,
  );

  /// 終えた軌跡 [trackId] を、点ごと消す。消したら true。
  ///
  /// 記録中(終了日時がない)の軌跡は消さずに false を返す。裏の記録処理が点を書き込み続けて
  /// いるので、消すと書き込みが外部キー制約で失敗するため。DB の条件で判定するので、
  /// 画面と裏の処理が同時に動いても記録中のものは消えない。
  Future<bool> deleteTrack(String trackId);
}

class LocalTrackRepository implements TrackRepository {
  LocalTrackRepository(this._db, {Random? random})
    : _random = random ?? Random.secure();

  final AppDatabase _db;
  final Random _random;

  @override
  Future<String> startTrack({
    required TrackSource source,
    required DateTime startedAt,
  }) async {
    final id = _newId();
    await _db
        .into(_db.tracks)
        .insert(
          TracksCompanion.insert(id: id, source: source, startedAt: startedAt),
        );
    return id;
  }

  @override
  Future<void> addPoint(String trackId, TrackPoint point) async {
    await _db
        .into(_db.trackPoints)
        .insert(
          TrackPointsCompanion.insert(
            trackId: trackId,
            recordedAt: point.recordedAt,
            lat: point.position.latitude,
            lon: point.position.longitude,
            accuracy: point.accuracy,
            altitude: Value(point.altitude),
            speed: Value(point.speed),
          ),
        );
  }

  @override
  Future<void> finishTrack(String trackId, DateTime endedAt) async {
    await (_db.update(_db.tracks)
          ..where((t) => t.id.equals(trackId) & t.endedAt.isNull()))
        .write(TracksCompanion(endedAt: Value(endedAt)));
  }

  @override
  Future<bool> deleteTrack(String trackId) async {
    // 点は外部キー(ON DELETE CASCADE)で一緒に消える
    final deleted = await (_db.delete(
      _db.tracks,
    )..where((t) => t.id.equals(trackId) & t.endedAt.isNotNull())).go();
    return deleted > 0;
  }

  @override
  Future<int> closeUnfinished() {
    return _db.transaction(() async {
      final open = await (_db.select(
        _db.tracks,
      )..where((t) => t.endedAt.isNull())).get();

      for (final track in open) {
        final lastAt = _db.trackPoints.recordedAt.max();
        final last =
            await (_db.selectOnly(_db.trackPoints)
                  ..addColumns([lastAt])
                  ..where(_db.trackPoints.trackId.equals(track.id)))
                .map((row) => row.read(lastAt))
                .getSingle();
        await finishTrack(track.id, last ?? track.startedAt);
      }
      return open.length;
    });
  }

  @override
  Future<Track?> fetchTrack(String trackId) async {
    final r = await (_db.select(
      _db.tracks,
    )..where((t) => t.id.equals(trackId))).getSingleOrNull();
    if (r == null) return null;
    return Track(
      id: r.id,
      source: r.source,
      startedAt: r.startedAt,
      endedAt: r.endedAt,
    );
  }

  @override
  Future<int> countPoints(String trackId) async {
    final count = _db.trackPoints.id.count();
    return (_db.selectOnly(_db.trackPoints)
          ..addColumns([count])
          ..where(_db.trackPoints.trackId.equals(trackId)))
        .map((row) => row.read(count) ?? 0)
        .getSingle();
  }

  @override
  Future<List<Track>> fetchTracks() async {
    final rows = await (_db.select(
      _db.tracks,
    )..orderBy([(t) => OrderingTerm.desc(t.startedAt)])).get();
    return [
      for (final r in rows)
        Track(
          id: r.id,
          source: r.source,
          startedAt: r.startedAt,
          endedAt: r.endedAt,
        ),
    ];
  }

  @override
  Future<List<TrackPoint>> fetchPoints(String trackId) async {
    final rows =
        await (_db.select(_db.trackPoints)
              ..where((p) => p.trackId.equals(trackId))
              ..orderBy([
                (p) => OrderingTerm.asc(p.recordedAt),
                (p) => OrderingTerm.asc(p.id),
              ]))
            .get();
    return rows.map(_toPoint).toList(growable: false);
  }

  @override
  Future<Map<String, List<TrackPoint>>> fetchPointsBetween(
    DateTime from,
    DateTime to,
  ) async {
    final rows =
        await (_db.select(_db.trackPoints)
              ..where(
                (p) =>
                    p.recordedAt.isBiggerOrEqualValue(from) &
                    p.recordedAt.isSmallerThanValue(to),
              )
              ..orderBy([
                (p) => OrderingTerm.asc(p.recordedAt),
                (p) => OrderingTerm.asc(p.id),
              ]))
            .get();
    // 時刻順に読んでいるので、Map の順番(最初の点が早い軌跡から)も古い順になる
    final byTrack = <String, List<TrackPoint>>{};
    for (final r in rows) {
      (byTrack[r.trackId] ??= []).add(_toPoint(r));
    }
    return byTrack;
  }

  static TrackPoint _toPoint(TrackPointRow r) => TrackPoint(
    recordedAt: r.recordedAt,
    position: LatLng(r.lat, r.lon),
    accuracy: r.accuracy,
    altitude: r.altitude,
    speed: r.speed,
  );

  @override
  Future<List<TrackSummary>> fetchSummaries() async {
    // 距離を出すには点が要るので、軌跡ごとに点を読む。散歩 1 回は数百点ほどで、
    // 記録が増えて遅くなったら、終えたときに距離を tracks に保存する形に変える。
    return [
      for (final track in await fetchTracks())
        _summarize(track, await fetchPoints(track.id)),
    ];
  }

  static TrackSummary _summarize(Track track, List<TrackPoint> points) =>
      TrackSummary(
        track: track,
        pointCount: points.length,
        distanceMeters: cleanedLengthMeters(cleanTrack(points)),
      );

  /// 128 ビットの乱数を 16 進数にした ID。
  /// 端末をまたいでも重ならないことだけが要件なので、UUID の形式にはしていない。
  String _newId() => [
    for (var i = 0; i < 16; i++)
      _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();
}
