// Android の裏の処理を操作する ForegroundTaskRecordingService のテスト。
//
// アプリの更新の直後にアプリを開くと、裏からの起動と画面からの開始が重なり、サービスは
// 動いているのに記録中の軌跡の ID を見失うことがある。そのときに「記録を始める」を押しても
// 失敗し続けないよう、サービスを作り直して新しい軌跡に記録させることを確かめる。
// flutter_foreground_task のプラットフォーム部分は偽物に差し替え、保存データはメモリに置く。
//
//   flutter test test/background_recording_service_test.dart

import 'package:app/features/tracks/background_recording.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:flutter_foreground_task/flutter_foreground_task_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// サービスが動いているかと、呼ばれた操作だけを持つ偽物。
class _FakePlatform extends FlutterForegroundTaskPlatform {
  _FakePlatform({required this.running});

  bool running;
  final calls = <String>[];

  @override
  Future<bool> get isRunningService async => running;

  @override
  Future<NotificationPermission> checkNotificationPermission() async =>
      NotificationPermission.granted;

  @override
  Future<void> startService({
    required AndroidNotificationOptions androidNotificationOptions,
    required IOSNotificationOptions iosNotificationOptions,
    required ForegroundTaskOptions foregroundTaskOptions,
    int? serviceId,
    List<ForegroundServiceTypes>? serviceTypes,
    required String notificationTitle,
    required String notificationText,
    NotificationIcon? notificationIcon,
    List<NotificationButton>? notificationButtons,
    String? notificationInitialRoute,
    Function? callback,
  }) async {
    calls.add('start');
    running = true;
  }

  @override
  Future<void> restartService() async => calls.add('restart');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakePlatform platform;
  late ForegroundTaskRecordingService service;

  void setUpWith({required bool running}) {
    SharedPreferences.setMockInitialValues({});
    FlutterForegroundTask.resetStatic();
    FlutterForegroundTask.skipServiceResponseCheck = true;
    platform = _FakePlatform(running: running);
    FlutterForegroundTaskPlatform.instance = platform;
    service = ForegroundTaskRecordingService();
    addTearDown(service.dispose);
  }

  test('サービスが止まっていれば、新しく始める', () async {
    setUpWith(running: false);

    expect(await service.start('track-1'), isNull);

    expect(platform.calls, ['start']);
    expect(await service.runningTrackId(), 'track-1');
  });

  test('サービスが動いたまま軌跡の ID を見失っていたら、作り直して新しい軌跡に記録させる', () async {
    setUpWith(running: true);
    // 動いているのに ID がない(以前は、ここで始めようとして失敗し続けていた)
    expect(await service.runningTrackId(), isNull);

    expect(await service.start('track-2'), isNull);

    expect(platform.calls, ['restart']);
    expect(await service.runningTrackId(), 'track-2');
  });
}
