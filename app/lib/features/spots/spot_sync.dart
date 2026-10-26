import 'dart:convert';

import 'package:flutter/services.dart' show AssetBundle, rootBundle;

import 'spot.dart';
import 'spot_repository.dart';
import 'survey_area.dart';

/// スポットを端末内 DB に取り込む。
///
/// 本来はサーバーからマス目(geohash)単位で受け取る部分。API ができるまでは、
/// 同梱した調査用アセットを全エリア分取り込んで代わりにしている。
class AssetSpotSync {
  AssetSpotSync(this._repository, {AssetBundle? bundle})
    : _bundle = bundle ?? rootBundle;

  final SpotRepository _repository;
  final AssetBundle _bundle;

  /// 起動のたびに呼ばれる。upsert なので、アセットを更新しても重複しない。
  Future<void> sync() async {
    for (final area in SurveyArea.values) {
      final raw = await _bundle.loadString(area.assetPath);
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final spots = (json['spots'] as List<dynamic>)
          .cast<Map<String, dynamic>>()
          .map(Spot.fromJson)
          .toList(growable: false);
      await _repository.upsertAll(spots);
    }
  }
}
