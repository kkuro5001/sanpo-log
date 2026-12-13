// 記録中の点の保存(RecordingSession)のテスト。
//
// 届いた点を順番どおりに保存して数を知らせること、続きから記録するときの数え方、
// 測位が止まったら記録を終えずに間を空けてやり直すこと(ADR 0039)、
// 保存できなかったときに失敗を知らせて測位をやめること、
// 止まっている間は測位を控えめにして動き出したら戻すこと、日が変わったら軌跡を分けること(ADR 0026)を確かめる。
// 偽の測位(FakePositionSource)とインメモリの DB を使う。
//
//   flutter test test/recording_session_test.dart

import 'package:app/core/database/app_database.dart';
import 'package:app/features/tracks/position_source.dart';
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
    DateTime? startedAt,
    Duration idleAfter = RecordingSession.defaultIdleAfter,
    List<(String, String, DateTime)>? changes,
    List<String>? interruptions,
    List<Duration> retryDelays = const [Duration(milliseconds: 10)],
  }) => RecordingSession(
    repository: repository,
    source: source,
    trackId: trackId,
    startedAt: startedAt,
    initialCount: initialCount,
    idleAfter: idleAfter,
    onPointSaved: (c) => counts?.add(c),
    onFailed: (r) => failures?.add(r),
    onTrackChanged: (previous, next, at) => changes?.add((previous, next, at)),
    onInterrupted: (r) => interruptions?.add(r),
    retryDelays: retryDelays,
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

  test('測位でエラーが出ても記録を終えず、間を空けて測位をやり直す', () async {
    final failures = <String>[];
    final interruptions = <String>[];
    final s = session(failures: failures, interruptions: interruptions)
      ..start();

    source.emit(_point(0, 34.1));
    await pumpEventQueue();
    // 位置情報をオフにしたときなど
    source.emitError(Exception('位置情報がオフです'));
    await pumpEventQueue();

    expect(failures, isEmpty);
    expect(interruptions.single, contains('位置情報がオフです'));
    // やり直すまでは測位していない
    expect(source.isListening, isFalse);

    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(source.isListening, isTrue);
    expect(source.requestedPowers.last, PositionPower.normal);

    // 同じ軌跡に続けて保存する
    source.emit(_point(60, 34.2));
    await pumpEventQueue();
    await s.stop();
    expect(await repository.fetchPoints(trackId), hasLength(2));
    expect(source.isListening, isFalse);
  });

  test('測位が続けて止まると、やり直すまでの間を延ばし、最後の間で試し続ける', () async {
    final interruptions = <String>[];
    final s = session(
      interruptions: interruptions,
      retryDelays: const [
        Duration(milliseconds: 10),
        Duration(milliseconds: 200),
      ],
    )..start();

    source.emitError(Exception('1 回目'));
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(source.isListening, isTrue);

    source.emitError(Exception('2 回目'));
    await Future<void>.delayed(const Duration(milliseconds: 40));
    // 2 回目は 200 ミリ秒空けるので、まだやり直していない
    expect(source.isListening, isFalse);
    await Future<void>.delayed(const Duration(milliseconds: 250));
    expect(source.isListening, isTrue);
    expect(interruptions, hasLength(2));
    await s.stop();
  });

  test('やり直しを待っている間に終えたら、もう測位しない', () async {
    final s = session(retryDelays: const [Duration(milliseconds: 20)])..start();

    source.emitError(Exception('GPS が使えません'));
    await pumpEventQueue();
    await s.stop();
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(source.isListening, isFalse);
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

  TrackPoint pointAt(DateTime at, double lat) =>
      TrackPoint(recordedAt: at, position: LatLng(lat, 135.4694), accuracy: 8);

  test('しばらく点が届かなければ測位を控えめにし、点が届いたら細かい測位に戻す', () async {
    const idle = Duration(milliseconds: 50);
    final s = session(idleAfter: idle)..start();
    expect(s.power, PositionPower.normal);

    await Future<void>.delayed(idle * 2);
    expect(s.power, PositionPower.saving);
    expect(source.requestedPowers, [
      PositionPower.normal,
      PositionPower.saving,
    ]);
    expect(source.isListening, isTrue);

    // 控えめな測位で届いた点(動き出した)も保存し、細かい測位に戻す
    source.emit(_point(0, 34.1));
    await pumpEventQueue();
    expect(s.power, PositionPower.normal);
    expect(source.requestedPowers.last, PositionPower.normal);
    expect(await repository.fetchPoints(trackId), hasLength(1));

    await s.stop();
    expect(source.isListening, isFalse);
  });

  test('点が届き続けている間は、細かい測位のまま', () async {
    const idle = Duration(milliseconds: 80);
    final s = session(idleAfter: idle)..start();

    for (var i = 0; i < 4; i++) {
      await Future<void>.delayed(idle ~/ 2);
      source.emit(_point(i * 5, 34.1 + i / 1000));
    }
    await pumpEventQueue();
    expect(s.power, PositionPower.normal);
    expect(source.requestedPowers, [PositionPower.normal]);
    await s.stop();
  });

  test('開始日と違う日の点が届いたら、今の軌跡を前の点の時刻で閉じて新しい軌跡に保存する', () async {
    final counts = <int>[];
    final changes = <(String, String, DateTime)>[];
    final s = session(counts: counts, changes: changes, startedAt: _t0)
      ..start();

    final lastOfDay = DateTime(2026, 11, 9, 23, 59, 50);
    final firstOfNext = DateTime(2026, 11, 10, 0, 0, 5);
    source.emit(_point(0, 34.1));
    source.emit(pointAt(lastOfDay, 34.2));
    source.emit(pointAt(firstOfNext, 34.3));
    await pumpEventQueue();
    await s.stop();

    expect(counts, [1, 2, 1]);
    final (previous, next, at) = changes.single;
    expect(previous, trackId);
    expect(next, s.trackId);
    expect(next, isNot(trackId));
    expect(at, firstOfNext);

    final first = (await repository.fetchTrack(trackId))!;
    expect(first.endedAt, lastOfDay);
    expect(await repository.fetchPoints(trackId), hasLength(2));
    final second = (await repository.fetchTrack(next))!;
    expect(second.startedAt, firstOfNext);
    expect(second.isFinished, isFalse);
    expect(await repository.fetchPoints(next), hasLength(1));
  });

  test('開始日時を渡さなければ、日が変わっても軌跡を分けない', () async {
    final s = session()..start();
    source.emit(_point(0, 34.1));
    source.emit(pointAt(DateTime(2026, 11, 10, 0, 0, 5), 34.2));
    await pumpEventQueue();
    await s.stop();

    expect(s.trackId, trackId);
    expect(await repository.fetchPoints(trackId), hasLength(2));
  });
}
