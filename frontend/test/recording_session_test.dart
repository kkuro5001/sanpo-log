// 記録中の点の保存(RecordingSession)のテスト。
//
// 届いた点を順番どおりに保存して数を知らせること、続きから記録するときの数え方、
// 測位が止まったとき・保存できなかったときに失敗を 1 回だけ知らせて測位をやめることを確かめる。
// 偽の測位(FakePositionSource)とインメモリの DB を使う。
//
//   flutter test test/recording_session_test.dart

import 'package:app/core/database/app_database.dart';
import 'package:app/features/tracks/recording_session.dart';
import 'package:app/features/tracks/track.dart';
import 'package:app/features/tracks/track_repository.dart';
import 'package:drift/native.dart';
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
  late LocalTrackRepository repository;
  late FakePositionSource source;
  late String trackId;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    repository = LocalTrackRepository(db);
    source = FakePositionSource();
    trackId = await repository.startTrack(
      source: TrackSource.appGps,
      startedAt: _t0,
    );
  });

  tearDown(() => db.close());

  RecordingSession session({
    List<int>? counts,
    List<String>? failures,
    int initialCount = 0,
  }) => RecordingSession(
    repository: repository,
    source: source,
    trackId: trackId,
    initialCount: initialCount,
    onPointSaved: (c) => counts?.add(c),
    onFailed: (r) => failures?.add(r),
  );

  test('届いた点を順番どおりに保存し、ここまでの数を知らせる', () async {
    final counts = <int>[];
    final s = session(counts: counts)..start();

    source.emit(_point(0, 34.1));
    source.emit(_point(5, 34.2));
    source.emit(_point(10, 34.3));
    await pumpEventQueue();
    await s.stop();

    expect(counts, [1, 2, 3]);
    final points = await repository.fetchPoints(trackId);
    expect([for (final p in points) p.position.latitude], [34.1, 34.2, 34.3]);
    expect(source.isListening, isFalse);
  });

  test('続きから記録するときは、すでにある点の数から数える', () async {
    final counts = <int>[];
    final s = session(counts: counts, initialCount: 7)..start();

    source.emit(_point(0, 34.1));
    await pumpEventQueue();
    await s.stop();

    expect(counts, [8]);
  });

  test('測位が止まったら、失敗を 1 回だけ知らせて測位をやめる', () async {
    final failures = <String>[];
    final s = session(failures: failures)..start();

    source.emit(_point(0, 34.1));
    await pumpEventQueue();
    source.emitError(Exception('GPS が使えません'));
    await pumpEventQueue();

    expect(failures, hasLength(1));
    expect(failures.single, contains('測位が止まった'));
    expect(source.isListening, isFalse);
    await s.stop();
    expect(await repository.fetchPoints(trackId), hasLength(1));
  });

  test('保存できなかったら、失敗を知らせて測位をやめる', () async {
    final failures = <String>[];
    final s = session(failures: failures)..start();

    // 軌跡を消してから点を流すと、外部キー制約で保存に失敗する
    await (db.delete(db.tracks)..where((t) => t.id.equals(trackId))).go();
    source.emit(_point(0, 34.1));
    await pumpEventQueue();

    expect(failures.single, contains('点を保存できなかった'));
    expect(source.isListening, isFalse);
    await s.stop();
  });
}
