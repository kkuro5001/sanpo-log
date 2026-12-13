// 振り返り画面(HistoryScreen)のテスト。
//
// 記録がないときの案内、最後に記録した日を最初に出すこと、日付の切り替えでその日の散歩だけが
// 並ぶこと、散歩をタップすると時間の範囲がその散歩に合うこと、選んだ範囲の軌跡が線と
// 「始」「終」の印で描かれること、線が時刻の順に伸びていく再生と、その操作を確かめる。散歩のまとめ(trackSummariesProvider)と範囲の点
// (rangePointsProvider)は差し替えるため、DB は使わない。地図タイルは読み込みに失敗するが、
// 判定には影響しない。
//
//   flutter test test/history_screen_test.dart

import 'package:app/core/map/sanpo_map.dart';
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
    // 地図は OSM で描く(Google マップはテストの中では描けない)
    mapRendererProvider.overrideWithValue(MapRenderer.osm),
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

/// 再生を最後まで進める。等速で 1 時間を 10 秒で描くので、テストの 10 分の散歩は 2 秒足りる。
Future<void> _finishReplay(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 2));
  await tester.pump();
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
    await _finishReplay(tester);

    final layers = tester
        .widgetList<PolylineLayer>(find.byType(PolylineLayer))
        .toList();
    // 一番下にすべての点の薄い線、その上に白い縁取りの線を 1 本、時刻で色を変えた線を重ねる
    expect(layers, hasLength(3));
    expect(layers.first.polylines, hasLength(2));
    expect(layers.first.polylines.first.color.a, lessThan(1));
    expect(layers[1].polylines.single.points, hasLength(3));
    final colored = layers.last.polylines;
    expect(colored, hasLength(2));
    // 18:30〜18:40 を 24 段階に分ける。区間の中間は 2.5 分(6 段階目)と 7.5 分(18 段階目)
    expect(colored.first.color, timeGradientColorAt(6.5 / timeGradientSteps));
    expect(colored.last.color, timeGradientColorAt(18.5 / timeGradientSteps));
    expect(find.text('18:30'), findsOneWidget); // 凡例
    expect(find.text('18:40'), findsNWidgets(2)); // 凡例と、再生を終えた操作バー
    expect(find.text('始'), findsOneWidget);
    expect(find.text('終'), findsOneWidget);
    // 10 分間 20m ほどしか動いていないので、1 か所の滞在になる
    expect(find.text('1'), findsOneWidget);
    expect(find.text('この範囲 20m ・ 10分 ・ 3 点 ・ 滞在 1 か所'), findsOneWidget);
    expect(find.text('この時間の記録はありません'), findsNothing);
  });

  testWidgets('精度の悪い点は色の線から外すが、すべての点の薄い線と点の数には含める', (tester) async {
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
    await _finishReplay(tester);

    final layers = tester
        .widgetList<PolylineLayer>(find.byType(PolylineLayer))
        .toList();
    final outline = layers[1].polylines;
    expect(outline.single.points, hasLength(3));
    // すべての点の薄い線は、精度の悪い点も通って時刻の順につなぐ
    final raw = {for (final l in layers.first.polylines) ...l.points};
    expect(raw, contains(const LatLng(34.7830, 135.4694)));
    expect(raw, hasLength(4));
    expect(find.text('この範囲 20m ・ 10分 ・ 4 点 ・ 滞在 1 か所'), findsOneWidget);
  });

  testWidgets('線を時刻の順に伸ばしていき、一時停止・速さの切り替え・もう一度再生ができる', (tester) async {
    _phoneSize(tester);
    await tester.pumpWidget(
      _app(
        [_mondayRecording],
        segments: [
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
    await tester.pump();

    List<LatLng> outline() => tester
        .widgetList<PolylineLayer>(find.byType(PolylineLayer))
        .elementAt(1)
        .polylines
        .expand((l) => l.points)
        .toList();

    // 読み込んだら自動で再生が始まる。0.9 秒 × 360 倍 = 5 分 24 秒 → 18:35:24
    expect(find.byTooltip('一時停止'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 900));
    expect(find.text('18:35'), findsOneWidget);
    // 18:30・18:35 の点と、18:35〜18:40 の間を補った点
    expect(outline(), hasLength(3));
    expect(outline().last.longitude, greaterThan(135.4694));
    expect(outline().last.longitude, lessThan(135.4695));
    expect(find.text('始'), findsOneWidget);
    expect(find.text('終'), findsNothing);
    // 滞在は 18:30 に始まっているので、もう番号が出る
    expect(find.text('1'), findsOneWidget);
    // 色の数は全体(18:30〜18:40)の時刻で決まる。18:30〜18:35 と 18:35〜18:35:24 の 2 本
    final colored = tester
        .widgetList<PolylineLayer>(find.byType(PolylineLayer))
        .last
        .polylines;
    expect(colored, hasLength(2));
    expect(colored.first.color, timeGradientColorAt(6.5 / timeGradientSteps));

    // 一時停止すると進まない
    await tester.tap(find.byTooltip('一時停止'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('18:35'), findsOneWidget);
    expect(find.byTooltip('再生'), findsOneWidget);

    // 2 倍にして続きを再生する。残り 4 分 36 秒は 720 倍で 0.4 秒足らず
    await tester.tap(find.text('×1'));
    await tester.pump();
    expect(find.text('×2'), findsOneWidget);
    await tester.tap(find.byTooltip('再生'));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(find.text('終'), findsOneWidget);
    expect(find.text('18:40'), findsNWidgets(2)); // 凡例と操作バー
    expect(outline(), hasLength(3));
    expect(find.byTooltip('もう一度再生'), findsOneWidget);

    // もう一度再生すると最初からになる
    await tester.tap(find.byTooltip('もう一度再生'));
    await tester.pump();
    expect(find.text('終'), findsNothing);
    expect(find.byTooltip('一時停止'), findsOneWidget);
    await _finishReplay(tester);
  });

  testWidgets('電車に乗った区間は破線で描き、歩いた距離とは別に出す', (tester) async {
    _phoneSize(tester);
    const degPerMeter = 1 / 111195;
    // 18:30 から 5 秒ごと。歩く(北へ 6.7m ずつ 10 点)→ 電車(100m ずつ 20 点)→ 歩く(10 点)
    TrackPoint at(int i, double north) => TrackPoint(
      recordedAt: DateTime(2026, 11, 9, 18, 30).add(Duration(seconds: i * 5)),
      position: LatLng(
        34.7810 + north * degPerMeter,
        135.4694 + (i.isEven ? 5 : -5) * degPerMeter / 0.8211,
      ),
      accuracy: 8,
    );
    final points = [
      for (var i = 0; i < 10; i++) at(i, i * 6.7),
      for (var i = 0; i < 20; i++) at(10 + i, 60.3 + (i + 1) * 100),
      for (var i = 0; i < 10; i++) at(30 + i, 2060.3 + (i + 1) * 6.7),
    ];
    await tester.pumpWidget(_app([_mondayRecording], segments: [points]));
    await tester.pump();
    await tester.pump();
    await _finishReplay(tester);

    final layers = tester
        .widgetList<PolylineLayer>(find.byType(PolylineLayer))
        .toList();
    // すべての点の薄い線、乗り物の破線、白い縁取り、色の線の 4 層
    expect(layers, hasLength(4));
    final vehicle = layers[1].polylines.single;
    expect(vehicle.pattern, isNot(const StrokePattern.solid()));
    // 乗る前の最後の点から、降りる前の最後の点まで
    expect(vehicle.points.first, points[9].position);
    expect(vehicle.points.last, points[29].position);
    // 歩いた線は乗る前と降りた後の 2 本
    expect(layers[2].polylines, hasLength(2));
    expect(find.textContaining('・ 乗り物 2.0km'), findsOneWidget);
  });

  testWidgets('精度の悪い点しかなくても、最初の点から時刻の順に線をつないで再生する', (tester) async {
    _phoneSize(tester);
    await tester.pumpWidget(
      _app(
        [_mondayRecording],
        segments: [
          [
            _point(30, 34.7810, accuracy: 80),
            _point(35, 34.7820, accuracy: 80),
            _point(40, 34.7830, accuracy: 80),
          ],
        ],
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump();

    List<PolylineLayer> layers() =>
        tester.widgetList<PolylineLayer>(find.byType(PolylineLayer)).toList();

    // 色の線は 1 本もないが、再生は始まり、始の印も出る
    expect(find.byTooltip('一時停止'), findsOneWidget);
    expect(find.text('始'), findsOneWidget);
    expect(find.text('この時間の記録はありません'), findsNothing);
    // 0.9 秒 × 360 倍 = 5 分 24 秒 → 18:35:24 までの線
    await tester.pump(const Duration(milliseconds: 900));
    final shown = {for (final l in layers().first.polylines) ...l.points};
    expect(shown, contains(const LatLng(34.7820, 135.4694)));
    expect(shown, isNot(contains(const LatLng(34.7830, 135.4694))));
    expect(layers().last.polylines, isEmpty);

    await _finishReplay(tester);
    final all = {for (final l in layers().first.polylines) ...l.points};
    expect(all, hasLength(3));
    expect(find.text('終'), findsOneWidget);
  });

  testWidgets('範囲に点がなければ、その旨を出す', (tester) async {
    _phoneSize(tester);
    await tester.pumpWidget(_app([_mondayRecording]));
    await tester.pump();
    await tester.pump();

    expect(find.text('この時間の記録はありません'), findsOneWidget);
    // 再生するものがないので操作バーは出さない
    expect(find.byType(Slider), findsNothing);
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
