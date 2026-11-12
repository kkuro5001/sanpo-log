/// 軌跡(散歩 1 回分の測位の記録)のモデル。
///
/// 1 回の記録を [Track]、その中の測位 1 回分を [TrackPoint] で表す。
/// 端末内 DB の `tracks` / `track_points`(frontend/lib/core/database/app_database.dart)に保存する。
/// 点は測位したままの値を持つ。ノイズ除去(features.md 2-2)は読むときに track_cleaner.dart で行い、
/// 保存する値には手を加えない(docs/adr/0015-save-raw-gps-points-on-manual-start.md)。
library;

import 'package:latlong2/latlong.dart';

/// 軌跡の入手元。enum の name で DB に保存する(ADR 0012)。
enum TrackSource {
  /// アプリ内の GPS 記録(ADR 0014)。
  appGps,

  /// Google マップのタイムラインからの取り込み(features.md 2-7、未実装)。
  googleTimeline,
}

/// 散歩 1 回分の記録。
class Track {
  const Track({
    required this.id,
    required this.source,
    required this.startedAt,
    this.endedAt,
  });

  /// 端末で作るランダムな ID。サーバーへ同期するときの冪等キーにもなる。
  final String id;
  final TrackSource source;
  final DateTime startedAt;

  /// 記録を終えた日時。記録中(またはアプリが落ちて終えられなかった)ときは null。
  final DateTime? endedAt;

  bool get isFinished => endedAt != null;
}

/// 測位 1 回分の点。
class TrackPoint {
  const TrackPoint({
    required this.recordedAt,
    required this.position,
    required this.accuracy,
    this.altitude,
    this.speed,
  });

  /// 端末が測位した日時(保存した日時ではない)。
  final DateTime recordedAt;
  final LatLng position;

  /// 水平方向の精度(m)。ノイズ除去で精度の悪い点を外すのに使う。
  final double accuracy;

  /// 高度(m)。取れない端末・ブラウザでは null。
  final double? altitude;

  /// 速度(m/s)。取れない端末・ブラウザでは null。ノイズ除去で使う。
  final double? speed;
}

/// 振り返りの一覧に出す、散歩 1 回分のまとめ。
class TrackSummary {
  const TrackSummary({
    required this.track,
    required this.pointCount,
    required this.distanceMeters,
  });

  final Track track;

  /// 保存した点の数。
  final int pointCount;

  /// ノイズを除いた線の長さ(m)。記録が途切れた区間をまたぐ距離は含めない(track_cleaner.dart)。
  final double distanceMeters;

  /// 歩いた時間。記録中(まだ終えていない)ときは null。
  Duration? get duration => switch (track.endedAt) {
    final endedAt? => endedAt.difference(track.startedAt),
    null => null,
  };
}

const _distance = Distance();

/// [points] を順につないだ長さ(m)。点が 2 つ未満なら 0。
double pathLengthMeters(List<LatLng> points) {
  var total = 0.0;
  for (var i = 1; i < points.length; i++) {
    total += _distance.as(LengthUnit.Meter, points[i - 1], points[i]);
  }
  return total;
}
