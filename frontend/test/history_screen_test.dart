// 振り返り画面(HistoryScreen)のテスト。
//
// 記録がないときの案内、最後に記録した日を最初に出すこと、日付の切り替えでその日の散歩だけが
// 並ぶこと、散歩をタップすると時間の範囲がその散歩に合うこと、選んだ範囲の軌跡が線と
// 「始」「終」の印で描かれることを確かめる。散歩のまとめ(trackSummariesProvider)と範囲の点
// (rangePointsProvider)は差し替えるため、DB は使わない。地図タイルは読み込みに失敗するが、
// 判定には影響しない。
//
//   flutter test test/history_screen_test.dart

import 'package:app/features/history/history_providers.dart';
import 'package:app/features/history/history_screen.dart';
import 'package:app/features/history/time_gradient.dart';
import 'package:app/features/tracks/track.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

/// 11月8日(日) 9:05〜10:10 の散歩。
final _sunday = TrackSummary(
  track: Track(
    id: 'a',
    source: TrackSource.appGps,
    startedAt: DateTime(2026, 11, 8, 9, 5),
    endedAt: DateTime(2026, 11, 8, 10, 10, 20),
  ),
  pointCount: 412,
  distanceMeters: 4321,
);

/// 11月9日(月) 18:30〜 記録中の散歩。
final _mondayRecording = TrackSummary(
  track: Track(
    id: 'b',
    source: TrackSource.appGps,
    startedAt: DateTime(2026, 11, 9, 18, 30),
  ),
  pointCount: 12,
  distanceMeters: 340,
);

TrackPoint _point(
  int minute,
  double lat, {
  double lon = 135.4694,
  double accuracy = 8,
}) => TrackPoint(
  recordedAt: DateTime(2026, 11, 9, 18, minute),
  position: LatLng(lat, lon),
  accuracy: accuracy,
);

Widget _app(
  List<TrackSummary> summaries, {
  List<List<TrackPoint>> segments = const [],
}) => ProviderScope(
  overrides: [
    trackSummariesProvider.overrideWith((ref) async => summaries),
    rangePointsProvider.overrideWith((ref) async => segments),
  ],
  child: const MaterialApp(home: HistoryScreen()),
);

void _phoneSize(WidgetTester tester) {
  tester.view.physicalSize = const Size(420, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('記録がないときは案内を出す', (tester) async {
    await tester.pumpWidget(_app(const []));
    await tester.pump();

    expect(find.text('まだ記録がありません'), findsOneWidget);
  });

  testWidgets('最後に記録した日を出し、日付を切り替えるとその日の散歩だけを並べる', (tester) async {
    _phoneSize(tester);
    // 新しい順(fetchSummaries と同じ)
    await tester.pumpWidget(_app([_mondayRecording, _sunday]));
    await tester.pump();

    expect(find.text('11月9日(月)'), findsOneWidget);
    expect(find.text('18:30〜'), findsOneWidget);
    expect(find.text('記録中 ・ 340m ・ 12 点'), findsOneWidget);
    expect(find.text('9:05〜10:10'), findsNothing);

    await tester.tap(find.byTooltip('前の日'));
    await tester.pump();

    expect(find.text('11月8日(日)'), findsOneWidget);
    expect(find.text('9:05〜10:10'), findsOneWidget);
    expect(find.text('1時間5分 ・ 4.3km ・ 412 点'), findsOneWidget);
    expect(find.text('18:30〜'), findsNothing);
  });

  testWidgets('散歩をタップすると、時間の範囲をその散歩の開始〜終了にする', (tester) async {
    _phoneSize(tester);
    await tester.pumpWidget(_app([_sunday]));
    await tester.pump();

    // 最初は一日全体
    expect(find.text('0:00〜24:00'), findsOneWidget);

    await tester.tap(find.text('9:05〜10:10'));
    await tester.pump();

    // 終了は分を切り上げる(10:10:20 → 10:11)
    expect(find.text('9:05〜10:11'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, '一日全体'));
    await tester.pump();
    expect(find.text('0:00〜24:00'), findsOneWidget);
  });

  testWidgets('選んだ範囲の軌跡を線で描き、始点・終点・滞在に印を付ける', (tester) async {
    _phoneSize(tester);
    await tester.pumpWidget(
      _app(
        [_mondayRecording],
        segments: [
          // 北へ約 11m、東へ約 9m の折れ線(間引かれない)
          [
            _point(30, 34.7810),
            _point(35, 34.7811),
            _point(40, 34.7811, lon: 135.4695),
          ],
        ],
      ),
    );
    await tester.pump();
    await tester.pump();

    final layers = tester
        .widgetList<PolylineLayer>(find.byType(PolylineLayer))
        .toList();
    // 下に白い縁取りの線を 1 本、その上に時刻で色を変えた線を重ねる
    expect(layers, hasLength(2));
    expect(layers.first.polylines.single.points, hasLength(3));
    final colored = layers.last.polylines;
    expect(colored, hasLength(2));
    // 18:30〜18:40 を 24 段階に分ける。区間の中間は 2.5 分(6 段階目)と 7.5 分(18 段階目)
    expect(colored.first.color, timeGradientColorAt(6.5 / timeGradientSteps));
    expect(colored.last.color, timeGradientColorAt(18.5 / timeGradientSteps));
    expect(find.text('18:30'), findsOneWidget); // 凡例
    expect(find.text('18:40'), findsOneWidget);
    expect(find.text('始'), findsOneWidget);
    expect(find.text('終'), findsOneWidget);
    // 10 分間 20m ほどしか動いていないので、1 か所の滞在になる
    expect(find.text('1'), findsOneWidget);
    expect(find.text('この範囲 20m ・ 10分 ・ 3 点 ・ 滞在 1 か所'), findsOneWidget);
    expect(find.text('この時間の記録はありません'), findsNothing);
  });

  testWidgets('精度の悪い点は線から外すが、点の数には含める', (tester) async {
    _phoneSize(tester);
    await tester.pumpWidget(
      _app(
        [_mondayRecording],
        segments: [
          [
            _point(30, 34.7810),
            _point(35, 34.7811),
            _point(37, 34.7830, accuracy: 100),
            _point(40, 34.7811, lon: 135.4695),
          ],
        ],
      ),
    );
    await tester.pump();
    await tester.pump();

    final outline = tester
        .widgetList<PolylineLayer>(find.byType(PolylineLayer))
        .first
        .polylines;
    expect(outline.single.points, hasLength(3));
    expect(find.text('この範囲 20m ・ 10分 ・ 4 点 ・ 滞在 1 か所'), findsOneWidget);
  });

  testWidgets('範囲に点がなければ、その旨を出す', (tester) async {
    _phoneSize(tester);
    await tester.pumpWidget(_app([_mondayRecording]));
    await tester.pump();
    await tester.pump();

    expect(find.text('この時間の記録はありません'), findsOneWidget);
  });

  test('時間・距離・時刻の表示の形', () {
    expect(formatDuration(const Duration(seconds: 30)), '1分未満');
    expect(formatDuration(const Duration(minutes: 42)), '42分');
    expect(formatDuration(const Duration(hours: 2)), '2時間0分');
    expect(formatDistance(999.4), '999m');
    expect(formatDistance(1250), '1.3km');
    expect(formatMinute(0), '0:00');
    expect(formatMinute(545), '9:05');
    expect(formatMinute(1440), '24:00');
  });
}
