import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/spots/spot.dart';

part 'app_database.g.dart';

/// 端末内に保存したスポット。
///
/// 画面は常にこのテーブルを読む(オフラインファースト)。サーバーから
/// 受け取ったスポットはここに upsert され、周辺検索も端末内で行う。
@DataClassName('SpotRow')
@TableIndex(name: 'spots_lat_lon', columns: {#lat, #lon})
class Spots extends Table {
  /// OSM の type + id に由来する一意な ID。差分同期の突き合わせキーにもなる。
  TextColumn get id => text()();
  TextColumn get name => text()();

  /// enum の name で保存する。ラベル(日本語)は表示の都合で変わりうるため。
  TextColumn get category => textEnum<SpotCategory>()();
  RealColumn get lat => real()();
  RealColumn get lon => real()();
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

@DriftDatabase(tables: [Spots])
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
  int get schemaVersion => 1;
}

final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});
