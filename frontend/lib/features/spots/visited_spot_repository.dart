/// 「行った」スポットの記録を端末内 DB(visited_spots)に読み書きする。
///
/// ホーム画面のスポットの詳細にある「行った」ボタンで付け外しし、提案一覧の
/// 「行ったことがない所だけ」の絞り込みに使う(features.md 1-12)。
/// スポットの表はマス目ごとに入れ替わるキャッシュなので、記録はスポットの ID だけで
/// 別の表に持つ。スポットがキャッシュから消えて取り直されても、同じ ID なら記録は残る
/// (ADR 0040)。
library;

import 'package:drift/drift.dart';

import '../../core/database/app_database.dart';

class VisitedSpotRepository {
  const VisitedSpotRepository(this._db);

  final AppDatabase _db;

  /// 「行った」にしたスポットの ID。付け外しするたびに流れ直す。
  Stream<Set<String>> watchIds() => _db
      .select(_db.visitedSpots)
      .watch()
      .map((rows) => {for (final r in rows) r.spotId});

  /// [spotId] を「行った」にする。すでに付いていれば、最初に付けた日時を残す。
  Future<void> markVisited(String spotId, {DateTime? at}) => _db
      .into(_db.visitedSpots)
      .insert(
        VisitedSpotsCompanion.insert(
          spotId: spotId,
          visitedAt: at ?? DateTime.now(),
        ),
        mode: InsertMode.insertOrIgnore,
      );

  /// [spotId] の「行った」を取り消す。
  Future<void> unmark(String spotId) => (_db.delete(
    _db.visitedSpots,
  )..where((v) => v.spotId.equals(spotId))).go();
}
