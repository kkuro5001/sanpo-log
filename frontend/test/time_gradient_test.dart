/// 時間のグラデーション(lib/features/history/time_gradient.dart)のテスト。
library;

import 'package:app/features/history/time_gradient.dart';
import 'package:app/features/tracks/track.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

final _t0 = DateTime.utc(2026, 11, 12, 9);

TrackPoint _p(int minute, double lat) => TrackPoint(
  recordedAt: _t0.add(Duration(minutes: minute)),
  position: LatLng(lat, 135.5),
  accuracy: 8,
);

void main() {
  test('色は最初の時刻が先頭の色、最後の時刻が末尾の色で、その間を補う', () {
    expect(timeGradientColorAt(0), timeGradientColors.first);
    expect(timeGradientColorAt(0.5), timeGradientColors[1]);
    expect(timeGradientColorAt(1), timeGradientColors.last);
    expect(timeGradientColorAt(-1), timeGradientColors.first);
  });

  test('点と点の間ごとに時刻の割合で色を決め、同じ色が続く間は 1 本にまとめる', () {
    // 0〜48 分を 24 段階に分けると 1 段階 2 分。0〜1 分の 2 区間は同じ段階
    final line = [_p(0, 34.700), _p(1, 34.701), _p(2, 34.702), _p(48, 34.703)];
    final colored = timeGradientLines([line]);

    expect(colored, hasLength(2));
    expect(colored.first.points, [
      line[0].position,
      line[1].position,
      line[2].position,
    ]);
    expect(colored.first.color, timeGradientColorAt(0.5 / timeGradientSteps));
    // 隣の線と端の点を共有して、途切れずにつながる
    expect(colored.last.points, [line[2].position, line[3].position]);
    // 2〜48 分の中間(25 分)は 12 段階目
    expect(colored.last.color, timeGradientColorAt(12.5 / timeGradientSteps));
  });

  test('色の範囲は、すべての線を通した最初〜最後の時刻にする', () {
    final morning = [_p(0, 34.700), _p(2, 34.701)];
    final evening = [_p(46, 34.710), _p(48, 34.711)];
    final colored = timeGradientLines([morning, evening]);

    expect(colored, hasLength(2));
    expect(colored.first.color, timeGradientColorAt(0.5 / timeGradientSteps));
    expect(colored.last.color, timeGradientColorAt(23.5 / timeGradientSteps));
    expect(timeSpanOf([morning, evening]), (
      start: morning.first.recordedAt,
      end: evening.last.recordedAt,
    ));
  });

  test('点が 2 つ未満の線は含めず、時刻が 1 つしかなければ先頭の色にする', () {
    expect(timeGradientLines(const []), isEmpty);
    expect(
      timeGradientLines([
        [_p(0, 34.7)],
      ]),
      isEmpty,
    );
    final same = timeGradientLines([
      [_p(0, 34.700), _p(0, 34.701)],
    ]);
    expect(same.single.color, timeGradientColorAt(0.5 / timeGradientSteps));
    expect(timeSpanOf(const []), isNull);
  });
}
