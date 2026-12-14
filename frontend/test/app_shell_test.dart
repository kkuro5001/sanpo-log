// アプリの外枠(AppShell)のタブ切り替えのテスト。
//
// 起動直後に地図タブが出ること、「振り返り」タブで振り返り画面に切り替わり、
// 「地図」タブで戻れることを確かめる。検索結果・現在地・記録の一覧は差し替えるため、DB や API・位置情報は使わない。
//
//   flutter test test/app_shell_test.dart

import 'package:app/core/map/sanpo_map.dart';
import 'package:app/features/history/history_providers.dart';
import 'package:app/features/location/location_providers.dart';
import 'package:app/features/shell/app_shell.dart';
import 'package:app/features/spots/spot_providers.dart';
import 'package:app/features/tracks/track_recorder.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  testWidgets('タブで地図と振り返りを切り替えられる', (tester) async {
    tester.view.physicalSize = const Size(420, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          // 地図は OSM で描く(Google マップはテストの中では描けない)
          mapRendererProvider.overrideWithValue(MapRenderer.osm),
          // 記録は自動で始めない(端末の GPS と DB を使わない)
          autoStartRecordingProvider.overrideWithValue(false),
          currentLocationProvider.overrideWith(
            (ref) async => const LocationAvailable(LatLng(34.7817, 135.4694)),
          ),
          spotsInRadiusProvider.overrideWith((ref) async => const []),
          // 「行った」の記録は DB を使わず、空にする
          visitedSpotIdsProvider.overrideWith((ref) => Stream.value(const {})),
          trackSummariesProvider.overrideWith((ref) async => const []),
        ],
        child: const MaterialApp(home: AppShell()),
      ),
    );
    await tester.pump();

    // 起動直後は地図タブ。振り返り画面は IndexedStack の裏にあり見えない。
    expect(find.textContaining('近くの寄り道'), findsOneWidget);
    expect(find.text('まだ記録がありません'), findsNothing);

    await tester.tap(find.text('振り返り'));
    await tester.pump();
    expect(find.text('まだ記録がありません'), findsOneWidget);
    expect(find.textContaining('近くの寄り道'), findsNothing);

    await tester.tap(find.text('地図'));
    await tester.pump();
    expect(find.textContaining('近くの寄り道'), findsOneWidget);
  });
}
