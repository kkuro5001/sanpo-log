// 裏の処理(Android のフォアグラウンドサービス)で記録するときの TrackRecorder のテスト。
//
// アプリを開き直したときに裏で続いている記録を「記録中」の表示に戻すこと、裏の処理から届く
// 点の数・通知のボタンでの終了を表示に反映すること、裏で記録中の軌跡を閉じないこと、
// 始められなかったときの後始末を確かめる。裏の処理は偽物(FakeRecordingService)に差し替え、
// DB はインメモリを使う。
//
//   flutter test test/track_recorder_background_test.dart

import 'package:app/core/database/app_database.dart';
import 'package:app/features/tracks/recording_service.dart';
import 'package:app/features/tracks/track.dart';
import 'package:app/features/tracks/track_recorder.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'helpers/fake_position_source.dart';
import 'helpers/fake_recording_service.dart';

final _t0 = DateTime(2026, 11, 9, 10);

TrackPoint _point(int seconds, double lat) => TrackPoint(
  recordedAt: _t0.add(Duration(seconds: seconds)),
  position: LatLng(lat, 135.4694),
  accuracy: 8,
);

void main() {
  late AppDatabase db;
  late FakeRecordingService service;
  late ProviderContainer c;
  late DateTime clock;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    service = FakeRecordingService();
    clock = _t0;
    c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        positionSourceProvider.overrideWithValue(FakePositionSource()),
        recordingServiceProvider.overrideWithValue(service),
        clockProvider.overrideWithValue(() => clock),
      ],
    );
  });

  tearDown(() async {
    c.dispose();
    await db.close();
  });

  TrackRecorder recorder() => c.read(trackRecorderProvider.notifier);
  TrackRecordingState state() => c.read(trackRecorderProvider);

  test('アプリを開き直したとき、裏で記録が続いていれば記録中の表示に戻す', () async {
    final repository = c.read(trackRepositoryProvider);
    final id = await repository.startTrack(
      source: TrackSource.appGps,
      startedAt: _t0,
    );
    await repository.addPoint(id, _point(0, 34.1));
    await repository.addPoint(id, _point(5, 34.2));
    service.running = id;

    c.listen(trackRecorderProvider, (_, _) {});
    await pumpEventQueue();

    final s = state();
    expect(s, isA<TrackRecordingActive>());
    expect((s as TrackRecordingActive).trackId, id);
    expect(s.startedAt, _t0);
    expect(s.pointCount, 2);
  });

  test('裏の処理から届いた点の数を出し、通知のボタンで終えたら記録していない表示に戻す', () async {
    c.listen(trackRecorderProvider, (_, _) {});
    await recorder().start();
    final id = service.started.single;

    service.emit(RecordingPointsSaved(id, 5));
    await pumpEventQueue();
    expect((state() as TrackRecordingActive).pointCount, 5);

    service.emit(RecordingStoppedOutside(id));
    await pumpEventQueue();
    expect(state(), isA<TrackRecordingIdle>());
  });

  test('裏の処理で記録が止まったら、理由を出して軌跡を閉じる', () async {
    c.listen(trackRecorderProvider, (_, _) {});
    await recorder().start();
    final id = service.started.single;

    service.emit(RecordingFailed(id, '測位が止まったため記録を終えました'));
    await pumpEventQueue();

    expect((state() as TrackRecordingIdle).error, '測位が止まったため記録を終えました');
    final track = await c.read(trackRepositoryProvider).fetchTrack(id);
    expect(track!.isFinished, isTrue);
  });

  test('裏で記録が続いているときは、新しく始めても終えられなかった軌跡を閉じない', () async {
    final repository = c.read(trackRepositoryProvider);
    final running = await repository.startTrack(
      source: TrackSource.appGps,
      startedAt: _t0,
    );
    c.listen(trackRecorderProvider, (_, _) {});
    await pumpEventQueue();
    // 表示が記録中に戻る前に「始める」が押された場合を再現するため、後から裏の記録を設定する
    service.running = running;

    await recorder().start();

    expect((await repository.fetchTrack(running))!.isFinished, isFalse);
  });

  test('記録を始められなかったら、作った軌跡を閉じて理由を出す', () async {
    service.startError = '記録を始められませんでした(テスト)';
    c.listen(trackRecorderProvider, (_, _) {});

    await recorder().start();

    expect((state() as TrackRecordingIdle).error, '記録を始められませんでした(テスト)');
    final track = (await c.read(trackRepositoryProvider).fetchTracks()).single;
    expect(track.isFinished, isTrue);
  });

  test('終えるときは裏の処理を止めてから、軌跡を閉じる', () async {
    c.listen(trackRecorderProvider, (_, _) {});
    await recorder().start();
    clock = _t0.add(const Duration(minutes: 30));

    await recorder().stop();

    expect(service.stopCount, 1);
    final track = (await c.read(trackRepositoryProvider).fetchTracks()).single;
    expect(track.endedAt, _t0.add(const Duration(minutes: 30)));
  });
}
