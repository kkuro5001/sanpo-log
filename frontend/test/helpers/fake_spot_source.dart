import 'package:app/core/geo/geohash.dart';
import 'package:app/features/spots/spot.dart';
import 'package:app/features/spots/spot_sync.dart';

/// 決まったスポットをマス目ごとに配る偽の取得元。呼ばれたマス目を記録する。
class FakeSpotSource implements SpotSource {
  FakeSpotSource(this.spots);

  List<Spot> spots;
  final requestedCells = <String>[];

  /// true のあいだは通信できない状態を再現する。
  bool offline = false;

  @override
  Future<List<Spot>> fetchCell(String cell) async {
    requestedCells.add(cell);
    if (offline) throw Exception('オフライン');
    return [
      for (final s in spots)
        if (encodeGeohash(s.position, precision: spotCellPrecision) == cell) s,
    ];
  }
}
