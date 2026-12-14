import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/spots/spot.dart';
import '../../features/tracks/track.dart';

part 'app_database.g.dart';

/// 端末内に保存したスポット。
///
/// 画面は常にこのテーブルを読む(オフラインファースト)。サーバーから
/// マス目単位で受け取ったスポットをここに保存し、周辺検索も端末内で行う。
/// 正本はサーバー側にあり、このテーブルは消えても取り直せるキャッシュである。
@DataClassName('SpotRow')
@TableIndex(name: 'spots_lat_lon', columns: {#lat, #lon})
@TableIndex(name: 'spots_geohash', columns: {#geohash})
class Spots extends Table {
  /// OSM の type + id に由来する一意な ID。差分同期の突き合わせキーにもなる。
  TextColumn get id => text()();
  TextColumn get name => text()();

  /// enum の name で保存する。ラベル(日本語)は表示の都合で変わりうるため。
  TextColumn get category => textEnum<SpotCategory>()();
  RealColumn get lat => real()();
  RealColumn get lon => real()();

  /// 座標の geohash(9 文字)。前方一致でマス目ごとの入れ替えに使う。
  TextColumn get geohash => text()();
  BoolColumn get isChain => boolean().withDefault(const Constant(false))();
  TextColumn get tags =>
      text().map(const _TagsConverter()).withDefault(const Constant('{}'))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// 補助タグを JSON 文字列として 1 列に収める。
/// 検索条件に使わない値なので、別テーブルに正規化するほどではない。
class _TagsConverter extends TypeConverter<Map<String, String>, String> {
  const _TagsConverter();

  @override
  Map<String, String> fromSql(String fromDb) =>
      (jsonDecode(fromDb) as Map<String, dynamic>).cast<String, String>();

  @override
  String toSql(Map<String, String> value) => jsonEncode(value);
}

/// 取得済みのマス目。
///
/// ここにあるマス目はサーバーに問い合わせずに端末内のスポットを使う。
/// 取得日時は差分同期・先読みの判断に使う予定。
@DataClassName('SpotCellRow')
class SpotCells extends Table {
  /// geohash のマス目(spotCellPrecision 文字)。
  TextColumn get geohash => text()();
  DateTimeColumn get fetchedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {geohash};
}

/// 軌跡(散歩 1 回分の記録)。
///
/// スポットと違い、端末にしかない記録が入る。スキーマを変えるときも作り直さず、
/// 中身を残したまま移す。
@DataClassName('TrackRow')
class Tracks extends Table {
  /// 端末で作るランダムな ID。サーバーへ同期するときの冪等キーにもなる。
  TextColumn get id => text()();

  /// enum の name で保存する(`appGps` / `googleTimeline`)。
  TextColumn get source => textEnum<TrackSource>()();
  DateTimeColumn get startedAt => dateTime()();

  /// 記録中、またはアプリが落ちて終えられなかったときは null。
  DateTimeColumn get endedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// 軌跡の点。測位したままの値を持つ(ノイズ除去は読むときに行う)。
@DataClassName('TrackPointRow')
@TableIndex(name: 'track_points_track_time', columns: {#trackId, #recordedAt})
// 振り返りで、日付と時間の範囲から点を探すため(軌跡をまたいで時刻だけで引く)
@TableIndex(name: 'track_points_time', columns: {#recordedAt})
class TrackPoints extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// 軌跡を消したら点も消す(履歴の削除、features.md 4-3)。
  TextColumn get trackId =>
      text().references(Tracks, #id, onDelete: KeyAction.cascade)();

  /// 端末が測位した日時。
  DateTimeColumn get recordedAt => dateTime()();
  RealColumn get lat => real()();
  RealColumn get lon => real()();

  /// 水平方向の精度(m)。
  RealColumn get accuracy => real()();
  RealColumn get altitude => real().nullable()();

  /// 速度(m/s)。
  RealColumn get speed => real().nullable()();
}

/// 「行った」スポット。スポットの詳細の「行った」ボタンで付ける(features.md 1-12)。
///
/// 軌跡と同じく、端末にしかない記録が入る。spots はマス目ごとに消して入れ替える
/// キャッシュなので、そこに列を足すと記録が消えてしまう。別の表にし、外部キーも張らず
/// スポットの ID だけを持つ(ADR 0040)。
@DataClassName('VisitedSpotRow')
class VisitedSpots extends Table {
  /// スポットの ID(Spots.id と同じ値)。
  TextColumn get spotId => text()();

  /// 初めて「行った」にした日時。
  DateTimeColumn get visitedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {spotId};
}

@DriftDatabase(tables: [Spots, SpotCells, Tracks, TrackPoints, VisitedSpots])
class AppDatabase extends _$AppDatabase {
  /// テストではインメモリの executor を渡す。
  AppDatabase([QueryExecutor? executor])
    : super(
        executor ??
            driftDatabase(
              name: 'sanpo',
              // Web 版の動作確認用。web/ に置いたファイルは drift と sqlite3 の
              // パッケージのバージョンに合わせて差し替える必要がある。
              web: DriftWebOptions(
                sqlite3Wasm: Uri.parse('sqlite3.wasm'),
                driftWorker: Uri.parse('drift_worker.js'),
              ),
            ),
      );

  @override
  int get schemaVersion => 5;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    beforeOpen: (details) async {
      // SQLite は既定で外部キー制約を見ないため、接続ごとに有効にする。
      await customStatement('PRAGMA foreign_keys = ON');
      if (!kIsWeb) {
        // Android では、画面と記録用の裏の処理(background_recording.dart)が別々に
        // この DB に接続して同時に書き込む。読み書きが互いを待たない WAL にし、
        // 書き込みが重なったときはエラーにせず最大 5 秒待つ。
        await customStatement('PRAGMA journal_mode = WAL');
        await customStatement('PRAGMA busy_timeout = 5000');
      }
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        // v2: geohash 列と取得済みマス目を追加。
        // スポットはキャッシュなので、作り直して取り直させる。
        await m.deleteTable(spots.actualTableName);
        await m.createTable(spots);
        await m.createIndex(spotsLatLon);
        await m.createIndex(spotsGeohash);
        await m.createTable(spotCells);
      }
      if (from < 3) {
        // v3: 軌跡の表を追加。
        await m.createTable(tracks);
        await m.createTable(trackPoints);
        await m.createIndex(trackPointsTrackTime);
      }
      if (from < 4) {
        // v4: 時刻だけで点を探す索引を追加。v3 から上げるときだけ作る
        // (v2 以前から上げるときは、上の createTable で表と一緒に作られている)。
        if (from == 3) await m.createIndex(trackPointsTime);
      }
      if (from < 5) {
        // v5: 「行った」スポットの表を追加。
        await m.createTable(visitedSpots);
      }
    },
  );
}

final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});
