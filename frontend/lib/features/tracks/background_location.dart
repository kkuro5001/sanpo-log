/// 位置情報の「常に許可」(Android の `ACCESS_BACKGROUND_LOCATION`)の確認と申請(ADR 0026)。
///
/// 記録用のフォアグラウンドサービスは、端末の再起動・アプリの更新のあとに裏から起動し直す
/// (background_recording.dart の `autoRunOnBoot` / `autoRunOnMyPackageReplaced`)。
/// Android 14 以降は、裏から起動した位置情報のサービスは「常に許可」がないと測位できないので、
/// 地図画面から利用者に「常に許可」を選んでもらう。許可しないと、画面を消している間は
/// 位置が 3 分に 1 回ほど、100m ほどの粗さでしか届かず(実機で確かめた。ADR 0037)、
/// 再起動・更新のあとは、次にアプリを開くまで止まる。
///
/// Android 11 以降は、アプリの中のダイアログでは「常に許可」を選べない。申請すると、
/// 端末の設定のこのアプリの位置情報の画面が開くので、そこで選んでもらう。
///
/// Android 以外(iOS・Web)ではこの仕組みを使わないので、許可済みとして扱う。
library;

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

/// 「常に許可」になっているか(Android 以外は true)。
/// 設定画面から戻ってきたときなどに invalidate して確かめ直す。
final backgroundLocationGrantedProvider = FutureProvider<bool>((ref) async {
  if (kIsWeb || !Platform.isAndroid) return true;
  return await Geolocator.checkPermission() == LocationPermission.always;
});

/// 「常に許可」を申請する関数。許可されたら true。テストで差し替える。
///
/// 「アプリの使用中のみ許可」になっているときに geolocator の requestPermission を呼ぶと、
/// マニフェストに ACCESS_BACKGROUND_LOCATION があるので、そちらを申請する
/// (Android 11 以降は設定画面が開く)。
final backgroundLocationRequestProvider = Provider<Future<bool> Function()>(
  (ref) => () async {
    final permission = await Geolocator.requestPermission();
    ref.invalidate(backgroundLocationGrantedProvider);
    return permission == LocationPermission.always;
  },
);

/// このアプリの設定画面を開く関数。申請しても設定画面が開かなかったとき
/// (前に断ったときなど)に、利用者が自分で「常に許可」を選べるようにする。
final openAppSettingsProvider = Provider<Future<void> Function()>(
  (ref) => () async {
    await Geolocator.openAppSettings();
  },
);
