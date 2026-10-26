import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import 'spot.dart';

/// スポットの取得元。
///
/// 現在はアプリに同梱したアセットから読む。将来は API + ローカル DB(drift)に
/// 差し替えるため、画面側はこのインターフェース越しにしか触らない。
abstract class SpotRepository {
  Future<List<Spot>> fetchAll();
}

/// 調査用:アセットの JSON を読む実装。
class AssetSpotRepository implements SpotRepository {
  const AssetSpotRepository({this.assetPath = 'assets/spots/toyonaka.json'});

  final String assetPath;

  @override
  Future<List<Spot>> fetchAll() async {
    final raw = await rootBundle.loadString(assetPath);
    final json = jsonDecode(raw) as Map<String, dynamic>;
    return (json['spots'] as List<dynamic>)
        .cast<Map<String, dynamic>>()
        .map(Spot.fromJson)
        .toList(growable: false);
  }
}
