/// 現在地の取得と、位置情報の権限の確認。
///
/// 起動時(地図の画面を開いたとき)に権限を確かめ、許可されていなければ OS の許可ダイアログを出す。
/// 使えないときは理由と直し方([LocationProblem])を返し、地図の画面が案内とボタンを出す。
/// 許可されたら、地図の現在地マーカーのために位置を追い続ける([livePositionProvider])。
library;

import 'package:flutter/foundation.dart';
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
  const LocationUnavailable(
    this.reason, {
    this.problem = LocationProblem.failed,
  });

  /// 画面に表示する理由(権限拒否・GPS オフなど)。
  final String reason;

  /// 何が原因か。地図の画面で、直すためのボタンを選ぶのに使う。
  final LocationProblem problem;
}

/// 現在地を使えない原因。
enum LocationProblem {
  /// 位置情報サービスがオフ。端末の位置情報の設定を開いて直す。
  serviceDisabled,

  /// 許可ダイアログで拒否された。もう一度許可ダイアログを出せる。
  denied,

  /// 端末(ブラウザ)の設定で拒否されている。許可ダイアログは出せず、アプリの設定を開いて直す。
  deniedForever,

  /// 権限はあるが、測位に失敗した(室内・タイムアウトなど)。
  failed,
}

/// 開発用の現在地の上書き。
///
/// 調査データのあるエリアを手元で確認するために使う。
///   flutter run --dart-define=SANPO_FAKE_LOCATION=34.7817,135.4694
const _fakeLocation = String.fromEnvironment('SANPO_FAKE_LOCATION');

/// 位置情報サービスと権限を確かめ、許可されていなければ OS の許可ダイアログで求める。
///
/// 使えないときは理由と原因を返す。使えるときは null。
/// 現在地の取得と、軌跡の記録(features/tracks/position_source.dart)の両方で使う。
Future<LocationUnavailable?> checkLocationAccess() async {
  if (!await Geolocator.isLocationServiceEnabled()) {
    return const LocationUnavailable(
      '端末の位置情報サービスがオフです',
      problem: LocationProblem.serviceDisabled,
    );
  }

  var permission = await Geolocator.checkPermission();
  if (permission == LocationPermission.denied) {
    permission = await Geolocator.requestPermission();
  }
  if (permission == LocationPermission.denied) {
    return const LocationUnavailable(
      '位置情報の利用が許可されていません',
      problem: LocationProblem.denied,
    );
  }
  if (permission == LocationPermission.deniedForever) {
    return const LocationUnavailable(
      '位置情報が端末の設定で拒否されています',
      problem: LocationProblem.deniedForever,
    );
  }
  return null;
}

/// 位置情報を直すための設定画面を開く。Web(ブラウザ)では開けないので何もしない。
Future<void> openLocationSettingsFor(LocationProblem problem) async {
  if (kIsWeb) return;
  switch (problem) {
    case LocationProblem.serviceDisabled:
      await Geolocator.openLocationSettings();
    case LocationProblem.deniedForever:
      await Geolocator.openAppSettings();
    case LocationProblem.denied || LocationProblem.failed:
      break;
  }
}

/// 起動時に一度だけ、権限を確かめて現在地を取る。
///
/// ここでは「権限の確認」と「地図の初期位置を決める」ことが目的。歩いて変わる現在地は
/// [livePositionProvider] で追う。invalidate すると、権限の確認からやり直す
/// (拒否されたあとにもう一度許可ダイアログを出すときに使う)。
final currentLocationProvider = FutureProvider<LocationState>((ref) async {
  if (_fakeLocation.isNotEmpty) {
    final parts = _fakeLocation.split(',');
    return LocationAvailable(
      LatLng(double.parse(parts[0]), double.parse(parts[1])),
    );
  }

  if (await checkLocationAccess() case final unavailable?) return unavailable;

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

/// 地図の現在地マーカー用に、歩いて変わる現在地を追う。
///
/// [currentLocationProvider] で権限が確かめられ、最初の位置が取れてから動く。最初にその位置を流し、
/// あとは 5m 動くたびに流す。地図の画面を開いている間だけ測位する(画面を消すと止まる)。
/// 散歩の記録(features/tracks/)とは別の測位で、こちらは保存しない。
final livePositionProvider = StreamProvider<LatLng>((ref) async* {
  final state = await ref.watch(currentLocationProvider.future);
  if (state is! LocationAvailable) return;
  yield state.position;
  if (_fakeLocation.isNotEmpty) return;

  yield* Geolocator.getPositionStream(
    locationSettings: const LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 5,
    ),
  ).map((p) => LatLng(p.latitude, p.longitude));
});

const _distance = Distance();

/// スポットを探す中心(提案範囲の円の中心)。
///
/// 現在地が選択中エリアの調査範囲内にあればそれを使い、範囲外(または取得
/// できない)ならエリアの中心に寄せる。調査データは半径 1km 分しかないため、
/// 現在地をそのまま使うとスポットが 1 件も出ない画面になるのを避けている。
/// 地図の表示位置と現在地マーカーは、これとは別に実際の現在地を使う。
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
