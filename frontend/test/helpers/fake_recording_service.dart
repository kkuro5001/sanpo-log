import 'dart:async';

import 'package:app/features/tracks/recording_service.dart';

/// 裏の処理(Android のフォアグラウンドサービス)の代わり。テスト側から出来事を流せる。
class FakeRecordingService implements RecordingService {
  /// 記録中の軌跡の ID。アプリを開き直したときに裏で記録が続いている状態を再現する。
  String? running;

  /// null 以外にすると、記録を始められない状態を再現する(値は理由)。
  String? startError;

  final started = <String>[];
  int stopCount = 0;
  final _events = StreamController<RecordingEvent>.broadcast();

  void emit(RecordingEvent event) => _events.add(event);

  @override
  Stream<RecordingEvent> get events => _events.stream;

  @override
  Future<String?> runningTrackId() async => running;

  @override
  Future<String?> start(String trackId) async {
    if (startError case final error?) return error;
    started.add(trackId);
    running = trackId;
    return null;
  }

  @override
  Future<void> stop() async {
    stopCount++;
    running = null;
  }

  @override
  void dispose() => unawaited(_events.close());
}
