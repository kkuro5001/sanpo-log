// 地図画面の「画面を消すと記録が粗くなります」の警告(位置情報の「常に許可」、ADR 0026)のテスト。
//
// 記録中で「常に許可」でないときだけ案内を出し、押すと理由のダイアログを経て申請すること、
// 申請しても許可されなかったら設定画面を開く SnackBar を出すことを確かめる。
// 記録の状態・権限の確認と申請は差し替えるため、端末の GPS・権限・DB は使わない。
//
//   flutter test test/background_location_prompt_test.dart

import 'package:app/core/map/sanpo_map.dart';
import 'package:app/features/home/home_map_screen.dart';
import 'package:app/features/location/location_providers.dart';
import 'package:app/features/spots/spot_providers.dart';
import 'package:app/features/tracks/background_location.dart';
import 'package:app/features/tracks/track_recorder.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

/// 記録中の状態のまま動かない記録処理。
class _Recording extends TrackRecorder {
  @override
  TrackRecordingState build() =>
      TrackRecordingActive(trackId: 't1', startedAt: DateTime(2026, 11, 30));
}

/// 記録していない状態のまま動かない記録処理。
class _Idle extends TrackRecorder {
  @override
  TrackRecordingState build() => const TrackRecordingIdle();
}

Widget _app({
  required bool recording,
  required bool granted,
  List<int>? requests,
  List<int>? settingsOpened,
  bool grantOnRequest = false,
}) => ProviderScope(
  overrides: [
    // 地図は OSM で描く(Google マップはテストの中では描けない)
    mapRendererProvider.overrideWithValue(MapRenderer.osm),
    currentLocationProvider.overrideWith(
      (ref) async => const LocationAvailable(LatLng(34.7817, 135.4694)),
    ),
    spotsInRadiusProvider.overrideWith((ref) async => const []),
    // 「行った」の記録は DB を使わず、空にする
    visitedSpotIdsProvider.overrideWith((ref) => Stream.value(const {})),
    trackRecorderProvider.overrideWith(recording ? _Recording.new : _Idle.new),
    backgroundLocationGrantedProvider.overrideWith((ref) async => granted),
    backgroundLocationRequestProvider.overrideWithValue(() async {
      requests?.add(1);
      return grantOnRequest;
    }),
    openAppSettingsProvider.overrideWithValue(() async {
      settingsOpened?.add(1);
    }),
  ],
  child: const MaterialApp(home: HomeMapScreen()),
);

void _phoneSize(WidgetTester tester) {
  tester.view.physicalSize = const Size(420, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('記録中で「常に許可」でなければ案内を出す', (tester) async {
    _phoneSize(tester);
    await tester.pumpWidget(_app(recording: true, granted: false));
    await tester.pump();

    expect(find.text('画面を消すと記録が粗くなります'), findsOneWidget);
    expect(find.text('記録中(0 点)'), findsOneWidget);
  });

  testWidgets('「常に許可」なら案内を出さない', (tester) async {
    _phoneSize(tester);
    await tester.pumpWidget(_app(recording: true, granted: true));
    await tester.pump();

    expect(find.text('画面を消すと記録が粗くなります'), findsNothing);
  });

  testWidgets('記録していなければ案内を出さない', (tester) async {
    _phoneSize(tester);
    await tester.pumpWidget(_app(recording: false, granted: false));
    await tester.pump();

    expect(find.text('画面を消すと記録が粗くなります'), findsNothing);
    expect(find.text('記録を始める'), findsOneWidget);
  });

  testWidgets('「あとで」では申請しない', (tester) async {
    _phoneSize(tester);
    final requests = <int>[];
    await tester.pumpWidget(
      _app(recording: true, granted: false, requests: requests),
    );
    await tester.pump();

    await tester.tap(find.text('画面を消すと記録が粗くなります'));
    await tester.pumpAndSettle();
    expect(find.text('位置情報を「常に許可」にしてください'), findsOneWidget);

    await tester.tap(find.text('あとで'));
    await tester.pumpAndSettle();
    expect(requests, isEmpty);
  });

  testWidgets('「設定する」で申請し、許可されなければ設定画面を開ける SnackBar を出す', (tester) async {
    _phoneSize(tester);
    final requests = <int>[];
    final opened = <int>[];
    await tester.pumpWidget(
      _app(
        recording: true,
        granted: false,
        requests: requests,
        settingsOpened: opened,
      ),
    );
    await tester.pump();

    await tester.tap(find.text('画面を消すと記録が粗くなります'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('設定する'));
    await tester.pumpAndSettle();

    expect(requests, [1]);
    expect(find.text('設定の「位置情報」で「常に許可」を選べます'), findsOneWidget);
    await tester.tap(find.text('設定を開く'));
    await tester.pump();
    expect(opened, [1]);
  });

  testWidgets('申請して許可されたら SnackBar は出さない', (tester) async {
    _phoneSize(tester);
    final requests = <int>[];
    await tester.pumpWidget(
      _app(
        recording: true,
        granted: false,
        requests: requests,
        grantOnRequest: true,
      ),
    );
    await tester.pump();

    await tester.tap(find.text('画面を消すと記録が粗くなります'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('設定する'));
    await tester.pumpAndSettle();

    expect(requests, [1]);
    expect(find.text('設定の「位置情報」で「常に許可」を選べます'), findsNothing);
  });
}
