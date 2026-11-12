/// 軌跡のノイズ除去(lib/features/tracks/track_cleaner.dart)のテスト。
///
/// 点は 5 秒ごと・北へ約 6.7m ずつ(約 1.3m/s、徒歩の速さ)を基本にし、そこに精度の悪い点・
/// 飛んだ点・途切れを混ぜて確かめる。
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:app/features/tracks/track.dart';
import 'package:app/features/tracks/track_cleaner.dart';

final _t0 = DateTime.utc(2026, 11, 12, 9);

/// 緯度 1m あたりの度(およそ)。
const _degPerMeter = 1 / 111195;

/// [second] 秒に、原点から北へ [north] m・東へ [east] m の点。
TrackPoint _p(
  int second, {
  double north = 0,
  double east = 0,
  double accuracy = 8,
}) => TrackPoint(
  recordedAt: _t0.add(Duration(seconds: second)),
  position: LatLng(
    34.7 + north * _degPerMeter,
    135.5 + east * _degPerMeter / 0.8211, // cos(34.7°)
  ),
  accuracy: accuracy,
);

/// 5 秒ごとに北へ 6.7m ずつ歩いた [count] 点。左右に ±[wiggle] m ぶらす(間引きで消えない幅にする)。
List<TrackPoint> _walk(int count, {int from = 0, double wiggle = 0}) => [
  for (var i = 0; i < count; i++)
    _p(
      from + i * 5,
      north: (from / 5 + i) * 6.7,
      east: i.isEven ? wiggle : -wiggle,
    ),
];

void main() {
  test('ノイズのない記録はそのまま 1 本の線になる', () {
    final points = _walk(10, wiggle: 5);
    final lines = cleanTrack(points);
    expect(lines, hasLength(1));
    expect(lines.single, points);
  });

  test('精度の悪い点を外す', () {
    final points = _walk(6, wiggle: 5);
    final bad = _p(12, north: 20, east: 40, accuracy: 50);
    final lines = cleanTrack([...points.take(3), bad, ...points.skip(3)]);
    expect(lines.single, points);
  });

  test('徒歩ではありえない速さで飛んだ点を外す', () {
    final points = _walk(6, wiggle: 5);
    // 前の点から 5 秒で約 100m(20m/s)。精度の値は良いのに位置が飛んでいる
    final jump = _p(12, north: 15, east: 100);
    final lines = cleanTrack([...points.take(3), jump, ...points.skip(3)]);
    expect(lines.single, points);
  });

  test('最初の点が飛んでいても、続けて外れたらそこから線を作り直す', () {
    final jump = _p(0, east: 300);
    final points = _walk(8, from: 5, wiggle: 5);
    final lines = cleanTrack([jump, ...points]);
    // 3 回続けて外れた 3 点目から線を始める。飛んだ 1 点だけの区間は捨てる
    expect(lines, hasLength(1));
    expect(lines.single, points.skip(2).toList());
  });

  test('長く点がなく、離れた場所に現れたら線を分ける', () {
    final before = _walk(4, wiggle: 5);
    // 最後の点から 3 分後・約 230m 先(約 1.3m/s。速さは徒歩のまま)
    final after = [
      for (final p in _walk(4, wiggle: 5))
        TrackPoint(
          recordedAt: p.recordedAt.add(const Duration(seconds: 195)),
          position: LatLng(
            p.position.latitude + 250 * _degPerMeter,
            p.position.longitude,
          ),
          accuracy: p.accuracy,
        ),
    ];
    final lines = cleanTrack([...before, ...after]);
    expect(lines, [before, after]);
    // 途切れた間の距離は含めない
    expect(
      cleanedLengthMeters(lines),
      closeTo(
        pathLengthMeters([for (final p in before) p.position]) +
            pathLengthMeters([for (final p in after) p.position]),
        0.01,
      ),
    );
  });

  test('立ち止まって点が出なかっただけなら(近い場所なら)線を分けない', () {
    final points = [
      ..._walk(4, wiggle: 5),
      // 2 分立ち止まり、5m ほど先で再び点が出る
      _p(135, north: 25, east: 5),
      _p(140, north: 31, east: -5),
    ];
    expect(cleanTrack(points), hasLength(1));
  });

  test('まっすぐ並んだ点は両端だけ残し、曲がり角は残す', () {
    final straight = _walk(10);
    expect(cleanTrack(straight).single, [straight.first, straight.last]);

    final corner = [
      for (var i = 0; i <= 5; i++) _p(i * 5, north: i * 6.7),
      for (var i = 1; i <= 5; i++) _p(25 + i * 5, north: 33.5, east: i * 6.7),
    ];
    expect(cleanTrack(corner).single, [corner.first, corner[5], corner.last]);
  });

  test('同じ時刻・同じ場所の重複は 1 つにする', () {
    final points = _walk(3, wiggle: 5);
    final lines = cleanTrack([points[0], points[1], points[1], points[2]]);
    expect(lines.single, points);
  });

  test('1 点だけの記録は残し、すべて外れたら空にする', () {
    final single = _p(0);
    expect(cleanTrack([single]), [
      [single],
    ]);
    expect(cleanTrack([_p(0, accuracy: 100), _p(5, accuracy: 100)]), isEmpty);
    expect(cleanTrack(const []), isEmpty);
  });
}
