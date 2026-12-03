// 散歩の記録(TrackRecorder)のテスト。
//
// 偽の測位(FakePositionSource)とインメモリの DB を使い、記録の開始 → 点の保存 →
// 終了の流れと、権限がないとき・測位が止まったときの動きを確かめる。端末の GPS は使わない。
//
//   flutter test test/track_recorder_test.dart

import 'package:app/core/database/app_database.dart';
import 'package:app/features/tracks/track.dart';
import 'package:app/features/tracks/track_recorder.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'helpers/fake_position_source.dart';

final _t0 = DateTime(2026, 11, 9, 10);

TrackPoint _point(int seconds, double lat) => TrackPoint(
  recordedAt: _t0.add(Duration(seconds: seconds)),
  position: LatLng(lat, 135.4694),
  accuracy: 8,
);

void main() {
  late AppDatabase db;
  late FakePositionSource source;
  late ProviderContainer container;
  late DateTime clock;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    source = FakePositionSource();
    clock = _t0;
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        positionSourceProvider.overrideWithValue(source),
        clockProvider.overrideWithValue(() => clock),
        // 自動の開始は最後のテストで確かめる。ほかのテストでは手で始める
        autoStartRecordingProvider.overrideWithValue(false),
      ],
    );
    // テスト中に状態が破棄されないよう購読しておく
    container.listen(trackRecorderProvider, (_, _) {});
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  TrackRecorder recorder() => container.read(trackRecorderProvider.notifier);
  TrackRecordingState state() => container.read(trackRecorderProvider);

  /// 点の書き込みは非同期に進むので、DB に届くまで待つ。
  Future<void> settle() => pumpEventQueue();

  test('始めてから終えるまでの点を 1 本の軌跡として保存する', () async {
    await recorder().start();
    expect(state(), isA<TrackRecordingActive>());
    expect(source.isListening, isTrue);

    source.emit(_point(0, 34.7817));
    source.emit(_point(5, 34.7818));
    source.emit(_point(10, 34.7819));
    await settle();
    expect((state() as TrackRecordingActive).pointCount, 3);

    clock = _t0.add(const Duration(minutes: 3));
    await recorder().stop();

    expect(state(), isA<TrackRecordingIdle>());
    expect((state() as TrackRecordingIdle).error, isNull);
    expect(source.isListening, isFalse);

    final repository = container.read(trackRepositoryProvider);
    final track = (await repository.fetchTracks()).single;
    expect(track.source, TrackSource.appGps);
    expect(track.startedAt, _t0);
    expect(track.endedAt, _t0.add(const Duration(minutes: 3)));
    expect(
      [
        for (final p in await repository.fetchPoints(track.id))
          p.position.latitude,
      ],
      [34.7817, 34.7818, 34.7819],
    );
  });

  test('終えた後に届いた点は保存しない', () async {
    await recorder().start();
    source.emit(_point(0, 34.1));
    await settle();
    await recorder().stop();

    source.emit(_point(5, 34.2));
    await settle();

    final repository = container.read(trackRepositoryProvider);
    final track = (await repository.fetchTracks()).single;
    expect(await repository.fetchPoints(track.id), hasLength(1));
  });

  test('位置情報を使えないときは軌跡を作らず、理由を状態に残す', () async {
    source.unavailableReason = '位置情報の利用が許可されていません';

    await recorder().start();

    expect(state(), isA<TrackRecordingIdle>());
    expect((state() as TrackRecordingIdle).error, '位置情報の利用が許可されていません');
    expect(source.isListening, isFalse);
    expect(
      await container.read(trackRepositoryProvider).fetchTracks(),
      isEmpty,
    );
  });

  test('測位が止まったら、それまでの点を残して記録を終える', () async {
    await recorder().start();
    source.emit(_point(0, 34.1));
    await settle();

    source.emitError(Exception('GPS が使えません'));
    await settle();

    expect(state(), isA<TrackRecordingIdle>());
    expect((state() as TrackRecordingIdle).error, contains('測位が止まった'));

    final repository = container.read(trackRepositoryProvider);
    final track = (await repository.fetchTracks()).single;
    expect(track.isFinished, isTrue);
    expect(await repository.fetchPoints(track.id), hasLength(1));
  });

  test('前回終えられなかった軌跡は、次に始めるときに閉じる', () async {
    final repository = container.read(trackRepositoryProvider);
    final previous = await repository.startTrack(
      source: TrackSource.appGps,
      startedAt: _t0.subtract(const Duration(days: 1)),
    );

    await recorder().start();

    final tracks = await repository.fetchTracks();
    expect(tracks, hasLength(2));
    final closed = tracks.firstWhere((t) => t.id == previous);
    expect(closed.endedAt, _t0.subtract(const Duration(days: 1)));
    expect(tracks.firstWhere((t) => t.id != previous).isFinished, isFalse);
  });

  test('記録中にもう一度始めても、軌跡は増えない', () async {
    await recorder().start();
    await recorder().start();

    expect(
      await container.read(trackRepositoryProvider).fetchTracks(),
      hasLength(1),
    );
  });
}
