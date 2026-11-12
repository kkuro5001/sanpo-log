/// 滞在の検出(lib/features/tracks/stay_detector.dart)のテスト。
///
/// 歩く点は 5 秒ごと・北へ約 6.7m ずつ(約 1.3m/s)。そこに、とどまる・点が出ない・
/// 遠くへ移動するなどの区間をつなげて確かめる。
library;

import 'package:app/features/tracks/stay_detector.dart';
import 'package:app/features/tracks/track.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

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

/// [from] 秒から 5 秒ごとに、北へ [startNorth] m から 6.7m ずつ歩いた [count] 点。
List<TrackPoint> _walk(int count, {int from = 0, double startNorth = 0}) => [
  for (var i = 0; i < count; i++) _p(from + i * 5, north: startNorth + i * 6.7),
];

void main() {
  test('歩き続けた記録には滞在がない', () {
    expect(detectStays(_walk(120)), isEmpty);
  });

  test('同じ場所に 5 分以上とどまったら、1 か所の滞在にする', () {
    final before = _walk(10); // 0〜45 秒、北へ 0〜60m
    // 50 秒〜8 分 50 秒、北へ 70m のあたりで ±10m 動き回る
    final staying = [
      for (var i = 0; i < 17; i++)
        _p(50 + i * 30, north: 70 + (i.isEven ? 5 : -5), east: i % 3 * 5.0),
    ];
    final after = _walk(10, from: 560, startNorth: 120);
    final stays = detectStays([...before, ...staying, ...after]);

    expect(stays, hasLength(1));
    final stay = stays.single;
    // 範囲(40m)に入る手前の歩いている点は含めず、とどまり始めた点(50 秒)から
    expect(stay.startedAt.difference(_t0).inSeconds, 50);
    // 次の点(560 秒)から歩いた分(約 45m ÷ 1.3m/s = 35 秒)を引くと、範囲内の最後の点
    // (530 秒)より前になる。そのときは最後の点の時刻を出た時刻にする
    expect(stay.endedAt.difference(_t0).inSeconds, 530);
    expect(stay.center.latitude, closeTo(34.7 + 70 * _degPerMeter, 15e-5));
  });

  test('立ち止まって点が出なかった間も、滞在に数える', () {
    // 30 秒で着き、10 分立ち止まる(distanceFilter で点が出ない)。5m 動いたところで点が出る
    final points = [
      ..._walk(7),
      _p(630, north: 45),
      ..._walk(5, from: 635, startNorth: 51.7),
    ];
    final stays = detectStays(points);

    expect(stays, hasLength(1));
    expect(stays.single.duration.inSeconds, closeTo(600, 40));
  });

  test('屋内で精度が落ちて点が外れても、同じ場所に戻れば滞在に数える', () {
    final points = [
      ..._walk(5), // 0〜20 秒、北へ 0〜27m
      // 店の中。精度が悪く外される点ばかり
      for (var s = 30; s < 900; s += 30) _p(s, north: 60, accuracy: 80),
      // 15 分後、入口から 20m ほどのところで点が戻る
      ..._walk(5, from: 900, startNorth: 45),
    ];
    final stays = detectStays(points);

    expect(stays, hasLength(1));
    expect(stays.single.duration.inMinutes, inInclusiveRange(13, 15));
  });

  test('信号待ちくらい(2 分)では滞在にしない', () {
    final points = [..._walk(7), ..._walk(7, from: 150, startNorth: 47)];
    expect(detectStays(points), isEmpty);
  });

  test('点が途切れて遠くに現れたとき、移動にかかった分は滞在に数えない', () {
    // 地下鉄などで 10 分のあいだに 1km 先へ(歩けば 13 分かかる距離)
    final points = [..._walk(5), ..._walk(5, from: 620, startNorth: 1027)];
    expect(detectStays(points), isEmpty);
  });

  test('滞在が 2 か所あれば、時刻順に返す', () {
    final points = [
      // 1 か所目: 0〜400 秒、点が出ないまま立ち止まる
      _p(0),
      _p(400, north: 5),
      ..._walk(20, from: 405, startNorth: 11.7), // 北へ約 140m 歩く
      // 2 か所目: 500〜1300 秒ごろ、北へ 140〜150m のあたりで立ち止まる
      _p(905, north: 145),
      _p(1300, north: 150),
      ..._walk(5, from: 1305, startNorth: 156.7),
    ];
    final stays = detectStays(points);

    expect(stays, hasLength(2));
    expect(stays.first.startedAt, _t0);
    expect(stays.first.endedAt.difference(_t0).inSeconds, 400);
    // 2 か所目は、起点の取り方で前後に分かれても 1 か所にまとめる
    expect(stays.last.startedAt.difference(_t0).inSeconds, 500);
    expect(stays.last.endedAt.difference(_t0).inSeconds, 1300);
  });
}
