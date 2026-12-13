/// 振り返り画面からの履歴の削除(features.md 4-3)のテスト。
///
/// 画面のテスト(history_screen_test.dart)はデータの provider を差し替えているが、
/// ここでは削除して読み直すところまで確かめるため、インメモリの DB を使う。
library;

import 'dart:io';

import 'package:app/core/map/sanpo_map.dart';
import 'package:app/core/database/app_database.dart';
import 'package:app/features/history/history_screen.dart';
import 'package:app/features/tracks/track.dart';
import 'package:app/features/tracks/track_recorder.dart';
import 'package:app/features/tracks/track_repository.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'helpers/fake_recording_service.dart';

final _t0 = DateTime(2026, 11, 9, 9, 5);

TrackPoint _point(int minute) => TrackPoint(
  recordedAt: _t0.add(Duration(minutes: minute)),
  position: LatLng(34.7810 + minute * 0.0001, 135.4694),
  accuracy: 8,
);

void main() {
  late AppDatabase db;
  late LocalTrackRepository repository;

  setUp(() {
    // 地図のタイルのキャッシュが保存先を path_provider に聞くので、一時フォルダを返す
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => Directory.systemTemp.path,
        );
    db = AppDatabase(NativeDatabase.memory());
    repository = LocalTrackRepository(db);
  });
  tearDown(() => db.close());

  Future<void> pumpHistory(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          // 地図は OSM で描く(Google マップはテストの中では描けない)
          mapRendererProvider.overrideWithValue(MapRenderer.osm),
          appDatabaseProvider.overrideWithValue(db),
          recordingServiceProvider.overrideWithValue(FakeRecordingService()),
          clockProvider.overrideWithValue(() => DateTime(2026, 11, 9, 20)),
        ],
        child: const MaterialApp(home: HistoryScreen()),
      ),
    );
    // DB の読み込みは実際の非同期処理なので、runAsync で待つ
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pumpAndSettle();
    }
  }

  testWidgets('メニューから確かめて散歩を削除すると、一覧から消える', (tester) async {
    final id = await tester.runAsync(() async {
      final id = await repository.startTrack(
        source: TrackSource.appGps,
        startedAt: _t0,
      );
      for (final m in [0, 5, 10]) {
        await repository.addPoint(id, _point(m));
      }
      await repository.finishTrack(id, _t0.add(const Duration(minutes: 10)));
      return id;
    });
    await pumpHistory(tester);
    await settle(tester);
    expect(find.text('9:05〜9:15'), findsWidgets);

    await tester.tap(find.byTooltip('メニュー'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('この散歩を削除'));
    await tester.pumpAndSettle();
    expect(find.text('この散歩を削除しますか?'), findsOneWidget);

    // キャンセルすると残る
    await tester.tap(find.text('キャンセル'));
    await tester.pumpAndSettle();
    expect(await tester.runAsync(() => repository.fetchTrack(id!)), isNotNull);

    await tester.tap(find.byTooltip('メニュー'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('この散歩を削除'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, '削除'));
    await settle(tester);

    expect(await tester.runAsync(() => repository.fetchTrack(id!)), isNull);
    expect(find.text('散歩を削除しました'), findsOneWidget);
    expect(find.text('まだ記録がありません'), findsOneWidget);
  });

  testWidgets('記録中の散歩にはメニューを出さない', (tester) async {
    await tester.runAsync(
      () => repository.startTrack(source: TrackSource.appGps, startedAt: _t0),
    );
    await pumpHistory(tester);
    await settle(tester);

    expect(find.textContaining('記録中'), findsWidgets);
    expect(find.byTooltip('メニュー'), findsNothing);
  });
}
