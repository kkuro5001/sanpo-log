/// 軌跡の再生の計算(lib/features/history/replay.dart)と、再生の途中の色
/// (time_gradient.dart の span)のテスト。
library;

import 'package:app/features/history/replay.dart';
import 'package:app/features/history/time_gradient.dart';
import 'package:app/features/tracks/track.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

final _t0 = DateTime.utc(2026, 11, 12, 9);

DateTime _at(int minute, [int second = 0]) =>
    _t0.add(Duration(minutes: minute, seconds: second));

TrackPoint _p(int minute, double lat, {double lon = 135.5}) => TrackPoint(
  recordedAt: _at(minute),
  position: LatLng(lat, lon),
  accuracy: 8,
);

void main() {
  group('ReplayTimeline', () {
    test('線と線の間は飛ばし、線ごとの時間をつないで再生の時間にする', () {
      // 9:00〜9:10 と 9:30〜9:50 の 2 本。間の 20 分は再生しない
      final timeline = ReplayTimeline([
        [_p(0, 34.70), _p(10, 34.71)],
        [_p(30, 34.72), _p(50, 34.73)],
      ]);

      expect(timeline.total, const Duration(minutes: 30));
      expect(timeline.timeAt(Duration.zero), _at(0));
      expect(timeline.timeAt(const Duration(minutes: 5)), _at(5));
      expect(timeline.timeAt(const Duration(minutes: 10)), _at(10));
      expect(timeline.timeAt(const Duration(minutes: 15)), _at(35));
      expect(timeline.timeAt(const Duration(minutes: 30)), _at(50));
      // 範囲の外は端に寄せる
      expect(timeline.timeAt(const Duration(minutes: -1)), _at(0));
      expect(timeline.timeAt(const Duration(hours: 2)), _at(50));
    });

    test('線の順番が時刻順でなくても、古い線から再生する', () {
      final timeline = ReplayTimeline([
        [_p(30, 34.72), _p(50, 34.73)],
        [_p(0, 34.70), _p(10, 34.71)],
      ]);

      expect(timeline.timeAt(const Duration(minutes: 5)), _at(5));
    });

    test('maxPause を渡すと、線の中で長く点が来なかった間も飛ばす', () {
      // 9:00〜9:10 の間に 1 分ごとの点、9:10 から 9:40 まで止まって、9:40〜9:45
      final timeline = ReplayTimeline([
        [
          for (var m = 0; m <= 10; m++) _p(m, 34.70 + m * 0.0001),
          _p(40, 34.72),
          _p(45, 34.73),
        ],
      ], maxPause: const Duration(minutes: 5));

      expect(timeline.total, const Duration(minutes: 15));
      expect(timeline.timeAt(const Duration(minutes: 10)), _at(10));
      // 止まっていた 30 分は飛ばし、次は 9:40 から
      expect(timeline.timeAt(const Duration(minutes: 12)), _at(42));
      // maxPause を渡さなければ飛ばさない
      expect(
        ReplayTimeline([
          [_p(0, 34.70), _p(10, 34.71), _p(40, 34.72), _p(45, 34.73)],
        ]).total,
        const Duration(minutes: 45),
      );
    });

    test('線がなければ長さ 0 で、時刻は null', () {
      final timeline = ReplayTimeline(const []);

      expect(timeline.total, Duration.zero);
      expect(timeline.timeAt(Duration.zero), isNull);
    });

    test('等速では 1 時間を 10 秒で描く', () {
      expect(
        const Duration(seconds: 10) * replayBaseRate,
        const Duration(hours: 1),
      );
    });
  });

  group('linesUntil', () {
    final line = [_p(0, 34.700), _p(10, 34.710), _p(20, 34.720, lon: 135.51)];

    test('時刻までの点を残し、次の点との間を時刻の割合で補った点を足す', () {
      final shown = linesUntil([line], _at(15));

      expect(shown, hasLength(1));
      expect(shown.single, hasLength(3));
      final last = shown.single.last;
      expect(last.recordedAt, _at(15));
      expect(last.position.latitude, closeTo(34.715, 1e-9));
      expect(last.position.longitude, closeTo(135.505, 1e-9));
    });

    test('時刻がちょうど点の時刻なら、補った点は足さない', () {
      final shown = linesUntil([line], _at(10));

      expect(shown.single.map((p) => p.recordedAt), [_at(0), _at(10)]);
    });

    test('まだ始まっていない線は含めず、終わった線はそのまま含める', () {
      final later = [_p(30, 34.73), _p(40, 34.74)];

      expect(linesUntil([line, later], _at(25)), [line]);
      expect(linesUntil([line, later], _at(0)).single, hasLength(1));
      expect(linesUntil([line, later], _at(-1)), isEmpty);
    });
  });

  test('再生の途中でも、全体の span を渡せば色は全体の時刻の割合で決まる', () {
    // 9:00〜9:48 を 24 段階に分けると 1 段階 2 分
    final line = [_p(0, 34.700), _p(4, 34.701), _p(48, 34.702)];
    final span = timeSpanOf([line])!;
    final shown = linesUntil([line], _at(4));

    final colored = timeGradientLines(shown, span: span);

    // 0〜4 分の中間は 2 分 → 1 段階目
    expect(colored.single.color, timeGradientColorAt(1.5 / timeGradientSteps));
    // span を渡さなければ、描いた部分だけで最後の色になる
    expect(
      timeGradientLines(shown).single.color,
      isNot(timeGradientColorAt(1.5 / timeGradientSteps)),
    );
  });
}
