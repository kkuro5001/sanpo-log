// 軌跡の保存先(LocalTrackRepository)のテスト。
//
// インメモリの SQLite に、軌跡の作成・点の追加・終了・終えられなかった軌跡の後始末が
// 正しく書き込まれることを確かめる。
//
//   flutter test test/track_repository_test.dart

import 'package:app/core/database/app_database.dart';
import 'package:app/features/tracks/track.dart';
import 'package:app/features/tracks/track_repository.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

final _t0 = DateTime(2026, 11, 9, 10);

TrackPoint _point(int seconds, double lat, {double? speed}) => TrackPoint(
  recordedAt: _t0.add(Duration(seconds: seconds)),
  position: LatLng(lat, 135.4694),
  accuracy: 8,
  speed: speed,
);

void main() {
  late AppDatabase db;
  late LocalTrackRepository repository;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repository = LocalTrackRepository(db);
  });

  tearDown(() => db.close());

  test('軌跡を作り、点を測位した順に読み出せる', () async {
    final id = await repository.startTrack(
      source: TrackSource.appGps,
      startedAt: _t0,
    );
    // 書き込みの順番と測位の順番が違っても、測位した順に返す
    await repository.addPoint(id, _point(10, 34.7818, speed: 1.2));
    await repository.addPoint(id, _point(5, 34.7817));
    await repository.finishTrack(id, _t0.add(const Duration(minutes: 1)));

    final points = await repository.fetchPoints(id);
    expect([for (final p in points) p.position.latitude], [34.7817, 34.7818]);
    expect(points.first.speed, isNull);
    expect(points.last.speed, 1.2);
    expect(points.last.accuracy, 8);

    final tracks = await repository.fetchTracks();
    expect(tracks, hasLength(1));
    expect(tracks.single.id, id);
    expect(tracks.single.source, TrackSource.appGps);
    expect(tracks.single.endedAt, _t0.add(const Duration(minutes: 1)));
  });

  test('軌跡ごとに別の ID が付き、点は混ざらない', () async {
    final a = await repository.startTrack(
      source: TrackSource.appGps,
      startedAt: _t0,
    );
    final b = await repository.startTrack(
      source: TrackSource.appGps,
      startedAt: _t0.add(const Duration(hours: 1)),
    );
    await repository.addPoint(a, _point(0, 34.1));
    await repository.addPoint(b, _point(0, 34.2));

    expect(a, isNot(b));
    expect(a, hasLength(32));
    expect((await repository.fetchPoints(a)).single.position.latitude, 34.1);
    expect((await repository.fetchPoints(b)).single.position.latitude, 34.2);
    // 新しい順
    expect([for (final t in await repository.fetchTracks()) t.id], [b, a]);
  });

  test('終えられなかった軌跡は、最後の点の時刻(点がなければ開始時刻)で閉じる', () async {
    final withPoints = await repository.startTrack(
      source: TrackSource.appGps,
      startedAt: _t0,
    );
    await repository.addPoint(withPoints, _point(30, 34.1));
    await repository.addPoint(withPoints, _point(90, 34.2));

    final empty = await repository.startTrack(
      source: TrackSource.appGps,
      startedAt: _t0.add(const Duration(hours: 1)),
    );

    final finished = await repository.startTrack(
      source: TrackSource.appGps,
      startedAt: _t0.add(const Duration(hours: 2)),
    );
    final finishedAt = _t0.add(const Duration(hours: 3));
    await repository.finishTrack(finished, finishedAt);

    expect(await repository.closeUnfinished(), 2);

    final endedAt = {
      for (final t in await repository.fetchTracks()) t.id: t.endedAt,
    };
    expect(endedAt[withPoints], _t0.add(const Duration(seconds: 90)));
    expect(endedAt[empty], _t0.add(const Duration(hours: 1)));
    expect(endedAt[finished], finishedAt);

    expect(await repository.closeUnfinished(), 0);
  });

  test('軌跡を消すと点も消える', () async {
    final id = await repository.startTrack(
      source: TrackSource.appGps,
      startedAt: _t0,
    );
    await repository.addPoint(id, _point(0, 34.1));

    await (db.delete(db.tracks)..where((t) => t.id.equals(id))).go();

    expect(await db.select(db.trackPoints).get(), isEmpty);
  });

  test('軌跡ごとに点の数と、点をつないだ距離をまとめる', () async {
    final walked = await repository.startTrack(
      source: TrackSource.appGps,
      startedAt: _t0,
    );
    // 緯度 0.001 度はおよそ 111m。3 点で約 222m
    await repository.addPoint(walked, _point(0, 34.7810));
    await repository.addPoint(walked, _point(60, 34.7820));
    await repository.addPoint(walked, _point(120, 34.7830));
    await repository.finishTrack(walked, _t0.add(const Duration(minutes: 2)));

    final recording = await repository.startTrack(
      source: TrackSource.appGps,
      startedAt: _t0.add(const Duration(hours: 1)),
    );

    final summaries = await repository.fetchSummaries();
    expect([for (final s in summaries) s.track.id], [recording, walked]);

    final first = summaries.last;
    expect(first.pointCount, 3);
    expect(first.distanceMeters, closeTo(222, 2));
    expect(first.duration, const Duration(minutes: 2));

    final current = summaries.first;
    expect(current.pointCount, 0);
    expect(current.distanceMeters, 0);
    expect(current.duration, isNull);
  });

  test('時刻の範囲で点を取り出し、軌跡ごとに分ける', () async {
    final a = await repository.startTrack(
      source: TrackSource.appGps,
      startedAt: _t0,
    );
    await repository.addPoint(a, _point(0, 34.10)); // 10:00:00
    await repository.addPoint(a, _point(600, 34.11)); // 10:10:00
    final b = await repository.startTrack(
      source: TrackSource.appGps,
      startedAt: _t0.add(const Duration(minutes: 30)),
    );
    await repository.addPoint(b, _point(1800, 34.20)); // 10:30:00
    await repository.addPoint(b, _point(3600, 34.21)); // 11:00:00

    // 10:05 以上 11:00 未満
    final got = await repository.fetchPointsBetween(
      _t0.add(const Duration(minutes: 5)),
      _t0.add(const Duration(hours: 1)),
    );
    expect(got.keys, [a, b]);
    expect([for (final p in got[a]!) p.position.latitude], [34.11]);
    expect([for (final p in got[b]!) p.position.latitude], [34.20]);

    expect(
      await repository.fetchPointsBetween(
        _t0.add(const Duration(hours: 2)),
        _t0.add(const Duration(hours: 3)),
      ),
      isEmpty,
    );
  });

  test('終えた軌跡をもう一度終えても、最初の終了日時を残す', () async {
    final id = await repository.startTrack(
      source: TrackSource.appGps,
      startedAt: _t0,
    );
    await repository.finishTrack(id, _t0.add(const Duration(minutes: 10)));
    await repository.finishTrack(id, _t0.add(const Duration(minutes: 11)));

    final track = await repository.fetchTrack(id);
    expect(track!.endedAt, _t0.add(const Duration(minutes: 10)));
  });

  test('軌跡を 1 件読み、点の数を数える', () async {
    final id = await repository.startTrack(
      source: TrackSource.appGps,
      startedAt: _t0,
    );
    await repository.addPoint(id, _point(0, 34.1));
    await repository.addPoint(id, _point(5, 34.2));

    expect((await repository.fetchTrack(id))!.startedAt, _t0);
    expect(await repository.fetchTrack('ない'), isNull);
    expect(await repository.countPoints(id), 2);
    expect(await repository.countPoints('ない'), 0);
  });

  test('終えた軌跡は点ごと消し、記録中の軌跡は消さない', () async {
    final finished = await repository.startTrack(
      source: TrackSource.appGps,
      startedAt: _t0,
    );
    await repository.addPoint(finished, _point(0, 34.1));
    await repository.addPoint(finished, _point(5, 34.2));
    await repository.finishTrack(finished, _t0.add(const Duration(minutes: 1)));
    final recording = await repository.startTrack(
      source: TrackSource.appGps,
      startedAt: _t0.add(const Duration(hours: 1)),
    );
    await repository.addPoint(recording, _point(3600, 34.3));

    expect(await repository.deleteTrack(finished), isTrue);
    expect(await repository.fetchTrack(finished), isNull);
    expect(await repository.countPoints(finished), 0);

    expect(await repository.deleteTrack(recording), isFalse);
    expect(await repository.fetchTrack(recording), isNotNull);
    expect(await repository.countPoints(recording), 1);

    // ないものを消しても false
    expect(await repository.deleteTrack(finished), isFalse);
  });
}
