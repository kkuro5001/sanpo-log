import 'package:app/core/database/app_database.dart';
import 'package:app/core/geo/geohash.dart';
import 'package:app/features/spots/spot.dart';
import 'package:app/features/spots/spot_repository.dart';
import 'package:app/features/spots/spot_sync.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'helpers/fake_spot_source.dart';

const _toyonaka = LatLng(34.7817, 135.4694);

const _park = Spot(
  id: 'n1',
  name: '近い公園',
  category: SpotCategory.park,
  position: LatLng(34.7820, 135.4694),
);
const _cafe = Spot(
  id: 'n2',
  name: '近い喫茶',
  category: SpotCategory.cafe,
  position: LatLng(34.7819, 135.4695),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late LocalSpotRepository repository;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repository = LocalSpotRepository(db);
  });

  tearDown(() => db.close());

  final cell = encodeGeohash(_toyonaka, precision: spotCellPrecision);

  Future<List<String>> namesAround() async => [
    for (final s in await repository.fetchAround(_toyonaka, 300)) s.name,
  ];

  test('未取得のマス目だけを取りに行く', () async {
    final source = FakeSpotSource([_park, _cafe]);
    final sync = SpotSync(repository, source);

    await sync.ensureCells({cell});
    await sync.ensureCells({cell});

    expect(source.requestedCells, [cell]);
    expect(await namesAround(), containsAll(['近い公園', '近い喫茶']));
  });

  test('取り直すとサーバー側で消えたスポットは端末からも消える', () async {
    await repository.replaceCell(cell, [_park, _cafe]);

    await repository.replaceCell(cell, [_park]);

    expect(await namesAround(), ['近い公園']);
  });

  test('取得に失敗しても、端末内にあるスポットは検索できる', () async {
    await repository.replaceCell(cell, [_park]);
    final source = FakeSpotSource([])..offline = true;
    final neighbor = encodeGeohash(
      const LatLng(34.7900, 135.4800),
      precision: spotCellPrecision,
    );

    await SpotSync(repository, source).ensureCells({cell, neighbor});

    expect(await namesAround(), ['近い公園']);
    // 失敗したマス目は取得済みにしない(次の機会に取り直す)
    expect(await repository.fetchedCells({neighbor}), isEmpty);
  });

  test('同梱アセットをマス目ごとに取り込める', () async {
    final sync = SpotSync(repository, AssetSpotSource());
    // 梅田の中心付近
    const umeda = LatLng(34.7025, 135.4959);

    await sync.ensureCells(geohashesCovering(umeda, 300));

    expect(await repository.fetchAround(umeda, 300), isNotEmpty);
  });
}
