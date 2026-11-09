import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../spots/survey_area.dart';

/// 現在地の取得結果。失敗理由を画面に出したいので、例外ではなく値で表す。
sealed class LocationState {
  const LocationState();
}

class LocationAvailable extends LocationState {
  const LocationAvailable(this.position);
  final LatLng position;
}

class LocationUnavailable extends LocationState {
  const LocationUnavailable(this.reason);

  /// 画面に表示する理由(権限拒否・GPS オフなど)。
  final String reason;
}

/// 開発用の現在地の上書き。
///
/// 調査データのあるエリアを手元で確認するために使う。
///   flutter run --dart-define=SANPO_FAKE_LOCATION=34.7817,135.4694
const _fakeLocation = String.fromEnvironment('SANPO_FAKE_LOCATION');

/// 位置情報サービスと権限を確かめ、許可されていなければ求める。
///
/// 使えないときは画面に出す理由を返す。使えるときは null。
/// 現在地の取得と、軌跡の記録(features/tracks/position_source.dart)の両方で使う。
Future<String?> checkLocationPermission() async {
  if (!await Geolocator.isLocationServiceEnabled()) {
    return '端末の位置情報サービスがオフです';
  }

  var permission = await Geolocator.checkPermission();
  if (permission == LocationPermission.denied) {
    permission = await Geolocator.requestPermission();
  }
  if (permission == LocationPermission.denied) {
    return '位置情報の利用が許可されていません';
  }
  if (permission == LocationPermission.deniedForever) {
    return '位置情報が端末設定で拒否されています';
  }
  return null;
}

/// 起動時に一度だけ現在地を取る。
///
/// 軌跡記録のような継続的な取得は別途ストリームで扱う。ここでは
/// 「地図の初期位置を決める」ことだけが目的。
final currentLocationProvider = FutureProvider<LocationState>((ref) async {
  if (_fakeLocation.isNotEmpty) {
    final parts = _fakeLocation.split(',');
    return LocationAvailable(
      LatLng(double.parse(parts[0]), double.parse(parts[1])),
    );
  }

  final reason = await checkLocationPermission();
  if (reason != null) return LocationUnavailable(reason);

  try {
    final p = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        // 室内などで測位に時間がかかっても画面を待たせ続けないよう上限を設ける
        timeLimit: Duration(seconds: 10),
      ),
    );
    return LocationAvailable(LatLng(p.latitude, p.longitude));
  } on Exception catch (e) {
    return LocationUnavailable('現在地を取得できませんでした($e)');
  }
});

const _distance = Distance();

/// 地図の中心。
///
/// 現在地が選択中エリアの調査範囲内にあればそれを使い、範囲外(または取得
/// できない)ならエリアの中心に寄せる。調査データは半径 1km 分しかないため、
/// 現在地をそのまま使うとスポットが 1 件も出ない画面になるのを避けている。
final mapCenterProvider = Provider<LatLng>((ref) {
  final area = ref.watch(selectedAreaProvider);
  final state = ref.watch(currentLocationProvider).value;

  if (state is LocationAvailable) {
    final d = _distance.as(LengthUnit.Meter, state.position, area.center);
    if (d <= SurveyArea.coverageMeters) return state.position;
  }
  return area.center;
});

/// 現在地が選択中エリアの外にあるか。画面に注意書きを出すために使う。
final isOutsideSurveyAreaProvider = Provider<bool>((ref) {
  final state = ref.watch(currentLocationProvider).value;
  if (state is! LocationAvailable) return false;
  final area = ref.watch(selectedAreaProvider);
  return _distance.as(LengthUnit.Meter, state.position, area.center) >
      SurveyArea.coverageMeters;
});
