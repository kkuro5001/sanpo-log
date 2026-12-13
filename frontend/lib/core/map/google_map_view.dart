/// [SanpoMap] を Google マップ(google_maps_flutter)で描く(Android・iOS)。
///
/// - 線: [SanpoMap.lineLayers] の何枚目かを zIndex にして、下から順に重ねる。
///   Google マップの線の太さは端末のピクセルで決まるので、論理ピクセルに画面の倍率をかけて渡す
/// - 印: [MapBadge] を画像に描いて渡す。同じ見た目の画像は作り直さない。
///   画像ができるまでの間(最初の 1 フレームほど)は出さない
/// - 現在地: Google マップに付いている青い点を使う(現在地のボタンは画面の側にあるので出さない)
/// - カメラ: 地図ができたときと [SanpoMap.fitKey] が変わったときに [SanpoMap.fit] で合わせる
///
/// マップ ID は使わない(マップ ID なしなら Maps SDK は無料で無制限。ADR 0038)。
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as gm;
import 'package:latlong2/latlong.dart';

import 'sanpo_map.dart';

class GoogleMapView extends StatefulWidget {
  const GoogleMapView({super.key, required this.map});

  final SanpoMap map;

  @override
  State<GoogleMapView> createState() => _GoogleMapViewState();
}

class _GoogleMapViewState extends State<GoogleMapView> {
  gm.GoogleMapController? _controller;

  /// 印の見た目ごとの画像。キーは [_badgeKey]。
  final _icons = <Object, gm.BitmapDescriptor>{};
  final _drawing = <Object>{};

  @override
  void didUpdateWidget(GoogleMapView old) {
    super.didUpdateWidget(old);
    if (old.map.controller != widget.map.controller) {
      old.map.controller?.detach();
      if (_controller != null) widget.map.controller?.attach(_move);
    }
    if (old.map.fitKey != widget.map.fitKey) _fit();
  }

  @override
  void dispose() {
    widget.map.controller?.detach();
    _controller?.dispose();
    super.dispose();
  }

  void _onMapCreated(gm.GoogleMapController controller) {
    _controller = controller;
    widget.map.controller?.attach(_move);
    _fit();
  }

  void _move(LatLng center, double zoom) {
    _controller?.animateCamera(
      gm.CameraUpdate.newLatLngZoom(toGoogle(center), zoom),
    );
  }

  /// [SanpoMap.fit] の点が収まるようにカメラを合わせる。
  Future<void> _fit() async {
    final controller = _controller;
    final fit = widget.map.fit;
    if (controller == null || fit == null || fit.points.isEmpty) return;
    final bounds = boundsOf(fit.points);
    final update = bounds.northeast == bounds.southwest
        ? gm.CameraUpdate.newLatLngZoom(bounds.northeast, fit.maxZoom)
        : gm.CameraUpdate.newLatLngBounds(bounds, _maxPadding(fit.padding));
    try {
      await controller.moveCamera(update);
    } catch (_) {
      // 地図の大きさが決まる前だと失敗することがあるので、少し待ってもう一度だけ試す
      await Future<void>.delayed(const Duration(milliseconds: 300));
      if (!mounted || _controller != controller) return;
      await controller.moveCamera(update);
    }
    if (!mounted || _controller != controller) return;
    if (await controller.getZoomLevel() > fit.maxZoom) {
      await controller.moveCamera(gm.CameraUpdate.zoomTo(fit.maxZoom));
    }
  }

  static double _maxPadding(EdgeInsets p) =>
      [p.left, p.top, p.right, p.bottom].reduce(math.max);

  /// まだ画像にしていない印を描く。できたら描き直す。
  void _prepareIcons(List<MapBadge> badges, double pixelRatio) {
    for (final b in badges) {
      final key = _badgeKey(b, pixelRatio);
      if (_icons.containsKey(key) || !_drawing.add(key)) continue;
      drawBadge(b, pixelRatio).then((icon) {
        if (!mounted) return;
        setState(() {
          _icons[key] = icon;
          _drawing.remove(key);
        });
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final map = widget.map;
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    _prepareIcons(map.badges, pixelRatio);

    return gm.GoogleMap(
      initialCameraPosition: gm.CameraPosition(
        target: toGoogle(map.initialCenter),
        zoom: map.initialZoom,
      ),
      onMapCreated: _onMapCreated,
      minMaxZoomPreference: gm.MinMaxZoomPreference(map.minZoom, map.maxZoom),
      padding: map.padding,
      myLocationEnabled: map.myLocation != null,
      myLocationButtonEnabled: false,
      zoomControlsEnabled: false,
      mapToolbarEnabled: false,
      circles: {
        for (final (i, c) in map.circles.indexed)
          gm.Circle(
            circleId: gm.CircleId('c$i'),
            center: toGoogle(c.center),
            radius: c.radiusMeters,
            fillColor: c.color,
            strokeColor: c.borderColor,
            strokeWidth: (c.borderWidth * pixelRatio).round(),
          ),
      },
      polylines: googleLines(map.lineLayers, pixelRatio),
      markers: {
        for (final (i, b) in map.badges.indexed)
          if (_icons[_badgeKey(b, pixelRatio)] case final icon?)
            gm.Marker(
              markerId: gm.MarkerId('b$i'),
              position: toGoogle(b.point),
              icon: icon,
              anchor: const Offset(0.5, 0.5),
              // 後ろの印ほど上に出す
              zIndexInt: i,
              consumeTapEvents: true,
              onTap: b.onTap,
            ),
      },
    );
  }
}

gm.LatLng toGoogle(LatLng p) => gm.LatLng(p.latitude, p.longitude);

/// [points] を囲む範囲。
gm.LatLngBounds boundsOf(List<LatLng> points) {
  var south = points.first.latitude, north = south;
  var west = points.first.longitude, east = west;
  for (final p in points.skip(1)) {
    south = math.min(south, p.latitude);
    north = math.max(north, p.latitude);
    west = math.min(west, p.longitude);
    east = math.max(east, p.longitude);
  }
  return gm.LatLngBounds(
    southwest: gm.LatLng(south, west),
    northeast: gm.LatLng(north, east),
  );
}

/// 線を Google マップの線にする。何枚目のレイヤーかを zIndex にし、太さに [pixelRatio] をかける。
/// 2 点に満たない線は描けないので除く。
Set<gm.Polyline> googleLines(List<List<MapLine>> layers, double pixelRatio) {
  return {
    for (final (z, layer) in layers.indexed)
      for (final (i, l) in layer.indexed)
        if (l.points.length >= 2)
          gm.Polyline(
            polylineId: gm.PolylineId('l$z-$i'),
            points: [for (final p in l.points) toGoogle(p)],
            color: l.color,
            width: math.max(1, (l.width * pixelRatio).round()),
            zIndex: z,
            jointType: gm.JointType.round,
            startCap: gm.Cap.roundCap,
            endCap: gm.Cap.roundCap,
            patterns: l.dashed
                ? [
                    gm.PatternItem.dash(10 * pixelRatio),
                    gm.PatternItem.gap(8 * pixelRatio),
                  ]
                : const [],
          ),
  };
}

/// 印の見た目を表すキー。同じキーなら同じ画像を使う。
Object _badgeKey(MapBadge b, double pixelRatio) => (
  b.size,
  b.color,
  b.borderColor,
  b.borderWidth,
  b.label,
  b.icon,
  b.foreground,
  pixelRatio,
);

/// 影の分だけ、丸の外に空ける幅(論理ピクセル)。
const _shadow = 3.0;

/// [MapBadge] を画像に描く。見た目は OSM の印(MapBadgeView)に合わせる。
Future<gm.BitmapDescriptor> drawBadge(MapBadge b, double pixelRatio) async {
  final full = b.size + _shadow * 2;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(pixelRatio);
  final center = Offset(full / 2, full / 2);
  final radius = b.size / 2;

  canvas.drawCircle(
    center,
    radius,
    Paint()
      ..color = Colors.black26
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5),
  );
  canvas.drawCircle(center, radius, Paint()..color = b.borderColor);
  canvas.drawCircle(center, radius - b.borderWidth, Paint()..color = b.color);

  final text = switch ((b.label, b.icon)) {
    (final String label, _) => TextSpan(
      text: label,
      style: TextStyle(
        color: b.foreground,
        fontSize: 12,
        fontWeight: FontWeight.bold,
      ),
    ),
    (_, final IconData icon) => TextSpan(
      text: String.fromCharCode(icon.codePoint),
      style: TextStyle(
        color: b.foreground,
        fontSize: 18,
        fontFamily: icon.fontFamily,
        package: icon.fontPackage,
      ),
    ),
    _ => null,
  };
  if (text != null) {
    final painter = TextPainter(text: text, textDirection: TextDirection.ltr)
      ..layout();
    painter.paint(
      canvas,
      center - Offset(painter.width / 2, painter.height / 2),
    );
  }

  final px = (full * pixelRatio).ceil();
  final image = await recorder.endRecording().toImage(px, px);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return gm.BitmapDescriptor.bytes(
    png!.buffer.asUint8List(),
    width: full,
    height: full,
  );
}
