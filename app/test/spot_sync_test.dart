import 'package:app/core/database/app_database.dart';
import 'package:app/features/spots/spot_repository.dart';
import 'package:app/features/spots/spot_sync.dart';
import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late LocalSpotRepository repository;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repository = LocalSpotRepository(db);
  });

  tearDown(() => db.close());

  Future<int> countSpots() => db.spots.count().getSingle();

  test('同梱アセットを取り込むと周辺検索で見つかる', () async {
    await AssetSpotSync(repository).sync();

    // 梅田の中心付近
    final spots = await repository.fetchAround(
      const LatLng(34.7025, 135.4959),
      300,
    );
    expect(spots, isNotEmpty);
  });

  test('2 回取り込んでも件数は増えない', () async {
    final sync = AssetSpotSync(repository);
    await sync.sync();
    final first = await countSpots();

    await sync.sync();

    expect(await countSpots(), first);
  });
}
