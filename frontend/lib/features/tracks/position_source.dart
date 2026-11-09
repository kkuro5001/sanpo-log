/// 軌跡の記録に使う、継続的な測位の取得元。
///
/// 記録処理(track_recorder.dart)はこのインターフェース越しに測位を受け取る。
/// テストでは偽物に差し替え、端末の GPS を使わずに記録の流れを確かめる。
///
/// [GeolocatorPositionSource] が実機用の実装。画面を消してポケットに入れたままでも
/// 測位を続けるため、Android はフォアグラウンドサービス(通知を出す)、iOS は
/// バックグラウンドでの位置情報の更新を使う(ADR 0014)。測位の間隔・精度の決め方は
/// ADR 0015。
library;

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../location/location_providers.dart';
import 'track.dart';

abstract class PositionSource {
  /// 測位を使えるか確かめ、必要なら権限を求める。
  /// 使えないときは画面に出す理由を返す。使えるときは null。
  Future<String?> ensureAvailable();

  /// 測位のたびに点を流すストリーム。購読をやめると測位も止まる。
  Stream<TrackPoint> watch();
}

class GeolocatorPositionSource implements PositionSource {
  const GeolocatorPositionSource();

  /// これより動かないと次の点を出さない(m)。
  /// 立ち止まっている間に同じ場所の点が積み上がるのを抑える。
  static const distanceFilterMeters = 5;

  /// Android で測位を求める間隔。
  static const androidInterval = Duration(seconds: 5);

  @override
  Future<String?> ensureAvailable() async =>
      (await checkLocationAccess())?.reason;

  @override
  Stream<TrackPoint> watch() {
    return Geolocator.getPositionStream(
      locationSettings: _settings(),
    ).map(_toPoint);
  }

  static LocationSettings _settings() {
    if (kIsWeb) {
      // Web はタブを開いている間しか測位できない。動作確認用。
      return const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: distanceFilterMeters,
      );
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return AndroidSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: distanceFilterMeters,
          intervalDuration: androidInterval,
          // 通知を出してフォアグラウンドサービスにすると、画面を消しても測位が続く。
          // 記録を始めるのは画面を開いているときなので、「常に許可」の権限は要らない。
          foregroundNotificationConfig: const ForegroundNotificationConfig(
            notificationTitle: 'sanpo+ で散歩を記録しています',
            notificationText: 'アプリを開いて「記録を終える」で止められます',
            notificationChannelName: '散歩の記録',
            // 画面を消している間に端末が眠り、点がまとめて届くのを防ぐ。
            enableWakeLock: true,
            setOngoing: true,
          ),
        );
      case TargetPlatform.iOS:
        return AppleSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: distanceFilterMeters,
          activityType: ActivityType.fitness,
          // 立ち止まったときに OS が測位を止めると、再開に気づけないことがある。
          pauseLocationUpdatesAutomatically: false,
          // Info.plist の UIBackgroundModes に location が必要。
          allowBackgroundLocationUpdates: true,
          showBackgroundLocationIndicator: true,
        );
      default:
        return const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: distanceFilterMeters,
        );
    }
  }

  static TrackPoint _toPoint(Position p) => TrackPoint(
    recordedAt: p.timestamp,
    position: LatLng(p.latitude, p.longitude),
    accuracy: p.accuracy,
    // 取れない端末では 0 が入る。0 と「取れない」を区別できないため、
    // altitudeAccuracy / speedAccuracy が 0 のときは null として保存する。
    altitude: p.altitudeAccuracy > 0 ? p.altitude : null,
    speed: p.speedAccuracy > 0 ? p.speed : null,
  );
}
