/// [SanpoMap] を flutter_map と OpenStreetMap のタイルで描く(Web など、Google マップを使わないとき)。
///
/// レイヤーは下から、タイル、円、線([SanpoMap.lineLayers] の 1 つずつが PolylineLayer 1 枚)、
/// 印と現在地(MarkerLayer 1 枚)、OSM の帰属表示の順に重ねる。
/// [SanpoMap.fitKey] が変わったら地図を作り直し、initialCameraFit で合わせ直す。
library;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'sanpo_map.dart';

class OsmMapView extends StatefulWidget {
  const OsmMapView({super.key, required this.map});

  final SanpoMap map;

  @override
  State<OsmMapView> createState() => _OsmMapViewState();
}

class _OsmMapViewState extends State<OsmMapView> {
  final _controller = MapController();

  @override
  void initState() {
    super.initState();
    widget.map.controller?.attach(_move);
  }

  @override
  void didUpdateWidget(OsmMapView old) {
    super.didUpdateWidget(old);
    if (old.map.controller != widget.map.controller) {
      old.map.controller?.detach();
      widget.map.controller?.attach(_move);
    }
  }

  @override
  void dispose() {
    widget.map.controller?.detach();
    _controller.dispose();
    super.dispose();
  }

  /// move() をビルド中に呼ぶとタイルレイヤーの更新が走らず地図が白いままになるため、
  /// フレーム描画後に実行する。
  void _move(LatLng center, double zoom) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _controller.move(center, zoom);
    });
  }

  @override
  Widget build(BuildContext context) {
    final map = widget.map;
    final fit = map.fit;
    return FlutterMap(
      key: ValueKey(map.fitKey),
      mapController: _controller,
      options: MapOptions(
        initialCenter: map.initialCenter,
        initialZoom: map.initialZoom,
        initialCameraFit: fit == null || fit.points.isEmpty
            ? null
            : CameraFit.coordinates(
                coordinates: fit.points,
                padding: fit.padding,
                maxZoom: fit.maxZoom,
              ),
        minZoom: map.minZoom,
        maxZoom: map.maxZoom,
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          // OSM のタイル利用規約で識別可能な UA が必須
          userAgentPackageName: 'dev.sanpoplus.app',
        ),
        if (map.circles.isNotEmpty)
          CircleLayer(
            circles: [
              for (final c in map.circles)
                CircleMarker(
                  point: c.center,
                  radius: c.radiusMeters,
                  useRadiusInMeter: true,
                  color: c.color,
                  borderColor: c.borderColor,
                  borderStrokeWidth: c.borderWidth,
                ),
            ],
          ),
        for (final layer in map.lineLayers)
          PolylineLayer(
            polylines: [
              for (final l in layer)
                Polyline(
                  points: l.points,
                  strokeWidth: l.width,
                  color: l.color,
                  pattern: l.dashed
                      ? StrokePattern.dashed(segments: const [10, 8])
                      : const StrokePattern.solid(),
                ),
            ],
          ),
        MarkerLayer(
          markers: [
            for (final b in map.badges)
              Marker(
                point: b.point,
                width: b.size,
                height: b.size,
                child: GestureDetector(
                  onTap: b.onTap,
                  child: MapBadgeView(badge: b),
                ),
              ),
            if (map.myLocation case final p?)
              Marker(
                point: p,
                width: 24,
                height: 24,
                child: const MapBadgeView(badge: myLocationBadge),
              ),
          ],
        ),
        const RichAttributionWidget(
          attributions: [TextSourceAttribution('OpenStreetMap contributors')],
        ),
      ],
    );
  }
}

/// OSM で現在地に出す印(青い丸に白い縁)。
const myLocationBadge = MapBadge(
  point: LatLng(0, 0),
  size: 24,
  color: Colors.blue,
  borderWidth: 3,
);

/// [MapBadge] を Flutter の部品として描く。
class MapBadgeView extends StatelessWidget {
  const MapBadgeView({super.key, required this.badge});

  final MapBadge badge;

  @override
  Widget build(BuildContext context) {
    final b = badge;
    return Container(
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: b.color,
        shape: BoxShape.circle,
        border: Border.all(color: b.borderColor, width: b.borderWidth),
        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 3)],
      ),
      child: switch ((b.label, b.icon)) {
        (final String label, _) => Text(
          label,
          style: TextStyle(
            color: b.foreground,
            fontSize: 12,
            fontWeight: FontWeight.bold,
          ),
        ),
        (_, final IconData icon) => Icon(icon, color: b.foreground, size: 18),
        _ => null,
      },
    );
  }
}
