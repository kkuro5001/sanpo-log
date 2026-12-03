/// 軌跡の記録に使う、継続的な測位の取得元。
///
/// 記録処理(track_recorder.dart)はこのインターフェース越しに測位を受け取る。
/// テストでは偽物に差し替え、端末の GPS を使わずに記録の流れを確かめる。
///
/// [GeolocatorPositionSource] が実機用の実装。画面を消してポケットに入れたままでも
/// 測位を続けるため、iOS はバックグラウンドでの位置情報の更新を使う(ADR 0014)。
/// Android は記録用のフォアグラウンドサービスの裏の処理で使う(background_recording.dart、
/// ADR 0018)。測位の間隔・精度の決め方は ADR 0015。
///
/// 常に記録するので(ADR 0026)、止まっている間は [PositionPower.saving] で間隔を空け、
/// 精度を落として電池を抑える。どちらで測位するかは記録処理(recording_session.dart)が決める。
library;

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../location/location_providers.dart';
import 'track.dart';

/// 測位の細かさ。
enum PositionPower {
  /// 歩いている間。5 秒おき・高い精度。
  normal,

  /// しばらく動いていない間。間隔を空け、精度を落として電池を抑える。
  /// 動き出したことに気づくためだけに使う。
  saving,
}

abstract class PositionSource {
  /// 測位を使えるか確かめ、必要なら権限を求める。
  /// 使えないときは画面に出す理由を返す。使えるときは null。
  Future<String?> ensureAvailable();

  /// 測位のたびに点を流すストリーム。購読をやめると測位も止まる。
  /// 細かさを変えるときは、購読をやめて [power] を変えて購読し直す。
  Stream<TrackPoint> watch({PositionPower power = PositionPower.normal});
}

class GeolocatorPositionSource implements PositionSource {
  const GeolocatorPositionSource({this.inForegroundService = false});

  /// すでにフォアグラウンドサービスの中で動いているか(Android の記録用の裏の処理)。
  /// そうでなければ、Android では geolocator 自身のフォアグラウンドサービス(通知つき)で
  /// 画面を消しても測位を続ける。
  final bool inForegroundService;

  /// これより動かないと次の点を出さない(m)。
  /// 立ち止まっている間に同じ場所の点が積み上がるのを抑える。
  static const distanceFilterMeters = 5;

  /// Android で測位を求める間隔。
  static const androidInterval = Duration(seconds: 5);

  /// 止まっている間([PositionPower.saving])の、次の点を出すまでに動く距離(m)。
  /// Wi-Fi・基地局での測位は数十 m ずれるので、ずれで歩き出したと見なさないよう大きめにする。
  static const savingDistanceFilterMeters = 50;

  /// 止まっている間に Android で測位を求める間隔。
  static const savingAndroidInterval = Duration(minutes: 1);

  @override
  Future<String?> ensureAvailable() async =>
      (await checkLocationAccess())?.reason;

  @override
  Stream<TrackPoint> watch({PositionPower power = PositionPower.normal}) {
    return Geolocator.getPositionStream(
      locationSettings: power == PositionPower.saving
          ? _savingSettings()
          : _settings(),
    ).map(_toPoint);
  }

  /// 止まっている間の設定。GPS を使わない精度(Android は電池と精度の釣り合いを取る測位)にする。
  LocationSettings _savingSettings() {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return AndroidSettings(
        accuracy: LocationAccuracy.medium,
        distanceFilter: savingDistanceFilterMeters,
        intervalDuration: savingAndroidInterval,
        foregroundNotificationConfig: inForegroundService
            ? null
            : _foregroundNotificationConfig,
      );
    }
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
      return AppleSettings(
        accuracy: LocationAccuracy.medium,
        distanceFilter: savingDistanceFilterMeters,
        activityType: ActivityType.fitness,
        pauseLocationUpdatesAutomatically: false,
        allowBackgroundLocationUpdates: true,
        showBackgroundLocationIndicator: true,
      );
    }
    return const LocationSettings(
      accuracy: LocationAccuracy.medium,
      distanceFilter: savingDistanceFilterMeters,
    );
  }

  static const _foregroundNotificationConfig = ForegroundNotificationConfig(
    notificationTitle: 'sanpo+ で散歩を記録しています',
    notificationText: 'アプリを開いている間は記録を続けます',
    notificationChannelName: '散歩の記録',
    // 画面を消している間に端末が眠り、点がまとめて届くのを防ぐ。
    enableWakeLock: true,
    setOngoing: true,
  );

  LocationSettings _settings() {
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
          // 記録用のサービスの中ではそちらが通知を出しているので、二重に出さない。
          foregroundNotificationConfig: inForegroundService
              ? null
              : _foregroundNotificationConfig,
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
