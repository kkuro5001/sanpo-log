import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

/// 散歩中に提案するスポット 1 件。
///
/// 現時点ではアセットの JSON から読む調査用のモデル。将来 API 由来のモデルに
/// 置き換わるが、画面側がカテゴリと座標しか見ない形にしておけば影響は小さい。
@immutable
class Spot {
  const Spot({
    required this.id,
    required this.name,
    required this.category,
    required this.position,
    this.isChain = false,
    this.tags = const {},
  });

  factory Spot.fromJson(Map<String, dynamic> json) {
    return Spot(
      id: json['id'] as String,
      name: json['name'] as String,
      category: SpotCategory.fromLabel(json['category'] as String),
      position: LatLng(
        (json['lat'] as num).toDouble(),
        (json['lon'] as num).toDouble(),
      ),
      isChain: json['isChain'] as bool? ?? false,
      tags: (json['tags'] as Map<String, dynamic>? ?? const {}).map(
        (k, v) => MapEntry(k, v.toString()),
      ),
    );
  }

  /// OSM の type + id に由来する一意な ID。
  final String id;
  final String name;
  final SpotCategory category;
  final LatLng position;

  /// チェーン店かどうか。OSM の brand タグ由来なので取りこぼしが多い。
  final bool isChain;

  /// wikipedia / opening_hours など、詳細表示に使う補助タグ。
  final Map<String, String> tags;
}

/// 独自カテゴリ。data/overpass_probe.py の CATEGORIES と対応させている。
enum SpotCategory {
  history('歴史', Icons.account_balance, Color(0xFF8D6E63)),
  sightseeing('観光・文化財', Icons.photo_camera, Color(0xFF5C6BC0)),
  park('公園・庭園', Icons.park, Color(0xFF43A047)),
  nature('自然', Icons.water, Color(0xFF26A69A)),
  worship('寺社・信仰', Icons.temple_buddhist, Color(0xFFAB47BC)),
  culture('文化施設', Icons.theater_comedy, Color(0xFFEF6C00)),
  plaza('市場・広場', Icons.storefront, Color(0xFFEC407A)),
  structure('建造物', Icons.architecture, Color(0xFF78909C)),
  cafe('喫茶', Icons.local_cafe, Color(0xFF6D4C41)),
  other('その他', Icons.place, Color(0xFF9E9E9E));

  const SpotCategory(this.label, this.icon, this.color);

  final String label;
  final IconData icon;
  final Color color;

  /// JSON 側は日本語ラベルで入っているため、ラベルから逆引きする。
  /// 未知のカテゴリが増えても落ちないよう other にフォールバックさせる。
  static SpotCategory fromLabel(String label) {
    for (final c in SpotCategory.values) {
      if (c.label == label) return c;
    }
    return SpotCategory.other;
  }
}
