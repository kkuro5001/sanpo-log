import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

/// 調査用に取得済みのエリア。
///
/// 「どんなスポットが取れるか」を都心・住宅地・ニュータウンで見比べるための、
/// この段階かぎりの仕組み。API からスポットを取るようになったら不要になる。
enum SurveyArea {
  umeda('梅田', 'assets/spots/umeda.json', LatLng(34.7025, 135.4959)),
  toyonaka('豊中', 'assets/spots/toyonaka.json', LatLng(34.7817, 135.4694)),
  senri('千里中央', 'assets/spots/senri.json', LatLng(34.8064, 135.4963));

  const SurveyArea(this.label, this.assetPath, this.center);

  final String label;
  final String assetPath;

  /// data/overpass_probe.py に渡した中心座標。
  final LatLng center;

  /// 取得時の半径(m)。この外側にはデータが存在しない。
  static const coverageMeters = 1000.0;
}

class SelectedArea extends Notifier<SurveyArea> {
  @override
  SurveyArea build() => SurveyArea.toyonaka;

  void select(SurveyArea area) => state = area;
}

final selectedAreaProvider = NotifierProvider<SelectedArea, SurveyArea>(
  SelectedArea.new,
);
