/// アプリで使う地図の部品(ADR 0038)。画面は「何を描くか」だけをこの部品に渡し、
/// 「どの地図で描くか」はここで決める。
///
/// - Android・iOS: Google マップ(google_maps_flutter、google_map_view.dart)。
///   API キーは `frontend/android/local.properties` の `MAPS_API_KEY` からビルドのときに読む
/// - Web とそれ以外: 今までどおり OpenStreetMap のタイル(flutter_map、osm_map_view.dart)。
///   Web で Google マップを使うには別の API キー(Maps JavaScript API)が要るため
///
/// 描くもの:
/// - [MapLine]: 線。[SanpoMap.lineLayers] の 1 つ目のリストがいちばん下に描かれる
/// - [MapCircle]: メートルで半径を決める円
/// - [MapBadge]: 丸い印(色・縁・文字かアイコン)。押せる
/// - [SanpoMap.myLocation]: 現在地。Google マップでは地図に付いている青い点で出す
///
/// カメラは [SanpoMapController] で動かすか、[SanpoMap.fit] で点が収まるように合わせる。
/// どちらの地図で描くかは [mapRendererProvider] で決める。テストでは OSM に差し替えて、
/// flutter_map のレイヤーの中身を確かめる(Google マップはテストの中では描けないため)。
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import 'google_map_view.dart';
import 'osm_map_view.dart';

/// 地図を描く仕組み。
enum MapRenderer { google, osm }

/// どちらの地図で描くか。Android・iOS は Google マップ、それ以外(Web など)は OSM。
final mapRendererProvider = Provider<MapRenderer>((ref) {
  if (kIsWeb) return MapRenderer.osm;
  return switch (defaultTargetPlatform) {
    TargetPlatform.android || TargetPlatform.iOS => MapRenderer.google,
    _ => MapRenderer.osm,
  };
});

/// 線 1 本。[width] は画面上の太さ(論理ピクセル)。
@immutable
class MapLine {
  const MapLine({
    required this.points,
    required this.color,
    required this.width,
    this.dashed = false,
  });

  final List<LatLng> points;
  final Color color;
  final double width;

  /// 破線にするか(10 描いて 8 空ける)。
  final bool dashed;
}

/// 半径をメートルで決める円。
@immutable
class MapCircle {
  const MapCircle({
    required this.center,
    required this.radiusMeters,
    required this.color,
    required this.borderColor,
    this.borderWidth = 1,
  });

  final LatLng center;
  final double radiusMeters;
  final Color color;
  final Color borderColor;
  final double borderWidth;
}

/// 地図に置く丸い印。中に [label](文字)か [icon] を出す。中心が [point] に来る。
@immutable
class MapBadge {
  const MapBadge({
    required this.point,
    required this.size,
    required this.color,
    this.borderColor = Colors.white,
    this.borderWidth = 2,
    this.label,
    this.icon,
    this.foreground = Colors.white,
    this.onTap,
  });

  final LatLng point;

  /// 直径(論理ピクセル)。
  final double size;
  final Color color;
  final Color borderColor;
  final double borderWidth;
  final String? label;
  final IconData? icon;

  /// 文字・アイコンの色。
  final Color foreground;
  final VoidCallback? onTap;
}

/// [points] が収まるようにカメラを合わせる指定。
@immutable
class MapFit {
  const MapFit({
    required this.points,
    this.padding = const EdgeInsets.all(40),
    this.maxZoom = 17,
  });

  final List<LatLng> points;
  final EdgeInsets padding;

  /// 合わせたときに、これより寄らない。
  final double maxZoom;
}

/// 地図のカメラを外から動かす。[SanpoMap] に渡すと、どちらの地図でも同じように動く。
class SanpoMapController {
  void Function(LatLng center, double zoom)? _move;
  ({LatLng center, double zoom})? _pending;

  /// [center] を中心に [zoom] で表示する。地図がまだできていなければ、できたときに動かす。
  void moveTo(LatLng center, double zoom) {
    final move = _move;
    if (move == null) {
      _pending = (center: center, zoom: zoom);
    } else {
      move(center, zoom);
    }
  }

  /// 地図の側から呼ぶ。待っていた移動があれば、ここで動かす。
  void attach(void Function(LatLng center, double zoom) move) {
    _move = move;
    if (_pending case final p?) {
      _pending = null;
      move(p.center, p.zoom);
    }
  }

  /// 地図の側から呼ぶ。
  void detach() => _move = null;
}

/// アプリの地図。描くものを受け取り、[mapRendererProvider] の地図で描く。
class SanpoMap extends ConsumerWidget {
  const SanpoMap({
    super.key,
    required this.initialCenter,
    required this.initialZoom,
    this.minZoom = 5,
    this.maxZoom = 18,
    this.controller,
    this.fit,
    this.fitKey,
    this.lineLayers = const [],
    this.circles = const [],
    this.badges = const [],
    this.myLocation,
    this.padding = EdgeInsets.zero,
  });

  final LatLng initialCenter;
  final double initialZoom;
  final double minZoom;
  final double maxZoom;
  final SanpoMapController? controller;

  /// 最初に、点が収まるようにカメラを合わせる。
  final MapFit? fit;

  /// これが変わったら、[fit] でカメラを合わせ直す。
  final Object? fitKey;

  /// 線。1 つ目のリストがいちばん下に描かれる。
  final List<List<MapLine>> lineLayers;
  final List<MapCircle> circles;

  /// 印。後ろのものほど上に描かれる。
  final List<MapBadge> badges;

  /// 現在地。null なら出さない。
  final LatLng? myLocation;

  /// 地図の上に重ねた部品で隠れる幅。Google マップのロゴや操作ボタンを、この内側に出す
  /// (ロゴは隠してはいけない)。OSM では使わない。
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return switch (ref.watch(mapRendererProvider)) {
      MapRenderer.google => GoogleMapView(map: this),
      MapRenderer.osm => OsmMapView(map: this),
    };
  }
}
