import 'dart:async';

import 'package:app/features/tracks/position_source.dart';
import 'package:app/features/tracks/track.dart';

/// テスト側から点を流せる偽の測位の取得元。
class FakePositionSource implements PositionSource {
  /// null 以外にすると、測位を使えない状態を再現する(値は理由)。
  String? unavailableReason;

  final _controller = StreamController<TrackPoint>.broadcast();

  /// 購読されたときの測位の細かさ。購読し直すたびに足す。
  final requestedPowers = <PositionPower>[];

  /// 購読されているか(記録中に測位しているか)。
  bool get isListening => _controller.hasListener;

  void emit(TrackPoint point) => _controller.add(point);

  void emitError(Object error) => _controller.addError(error);

  @override
  Future<String?> ensureAvailable() async => unavailableReason;

  @override
  Stream<TrackPoint> watch({PositionPower power = PositionPower.normal}) {
    requestedPowers.add(power);
    return _controller.stream;
  }
}
