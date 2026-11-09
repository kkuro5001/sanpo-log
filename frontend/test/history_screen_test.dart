// 振り返り画面(HistoryScreen)の一覧のテスト。
//
// 記録がないときの案内と、記録した散歩が日付・時刻・時間・距離・点の数つきで新しい順に並ぶこと、
// 記録中のものが「記録中」と出ることを確かめる。一覧のデータ(trackSummariesProvider)は
// 差し替えるため、DB は使わない。
//
//   flutter test test/history_screen_test.dart

import 'package:app/features/history/history_providers.dart';
import 'package:app/features/history/history_screen.dart';
import 'package:app/features/tracks/track.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(List<TrackSummary> summaries) => ProviderScope(
  overrides: [trackSummariesProvider.overrideWith((ref) async => summaries)],
  child: const MaterialApp(home: HistoryScreen()),
);

void main() {
  testWidgets('記録がないときは案内を出す', (tester) async {
    await tester.pumpWidget(_app(const []));
    await tester.pump();

    expect(find.text('まだ記録がありません'), findsOneWidget);
  });

  testWidgets('記録した散歩を、時刻・時間・距離・点の数つきで並べる', (tester) async {
    await tester.pumpWidget(
      _app([
        TrackSummary(
          track: Track(
            id: 'b',
            source: TrackSource.appGps,
            startedAt: DateTime(2026, 11, 9, 18, 30),
          ),
          pointCount: 12,
          distanceMeters: 340,
        ),
        TrackSummary(
          track: Track(
            id: 'a',
            source: TrackSource.appGps,
            startedAt: DateTime(2026, 11, 8, 9, 5),
            endedAt: DateTime(2026, 11, 8, 10, 10),
          ),
          pointCount: 412,
          distanceMeters: 4321,
        ),
      ]),
    );
    await tester.pump();

    expect(find.text('まだ記録がありません'), findsNothing);
    // 記録中(終えていない)もの
    expect(find.text('11月9日(月) 18:30〜'), findsOneWidget);
    expect(find.text('記録中 ・ 340m ・ 12 点'), findsOneWidget);
    // 終えたもの
    expect(find.text('11月8日(日) 9:05〜10:10'), findsOneWidget);
    expect(find.text('1時間5分 ・ 4.3km ・ 412 点'), findsOneWidget);
  });

  test('時間・距離の表示の形', () {
    expect(formatDuration(const Duration(seconds: 30)), '1分未満');
    expect(formatDuration(const Duration(minutes: 42)), '42分');
    expect(formatDuration(const Duration(hours: 2)), '2時間0分');
    expect(formatDistance(999.4), '999m');
    expect(formatDistance(1250), '1.3km');
  });
}
