import 'dart:convert';

import 'package:flutter/services.dart' show AssetBundle, rootBundle;
import 'package:http/http.dart' as http;

import '../../core/geo/geohash.dart';
import 'spot.dart';
import 'spot_repository.dart';
import 'survey_area.dart';

/// マス目単位でスポットを配る取得元。本番ではサーバーの API がこれになる。
abstract class SpotSource {
  /// マス目 [cell] に含まれるスポット。1 件もなければ空のリストを返す。
  Future<List<Spot>> fetchCell(String cell);
}

/// サーバーの API(`GET /cells/{geohash}/spots`)から取得する。
///
/// 通信の失敗・タイムアウト・200 以外の応答は例外にする。SpotSync が例外を
/// 受けてそのマス目を飛ばし、端末内のデータで検索を続ける。
class ApiSpotSource implements SpotSource {
  ApiSpotSource({required this.baseUrl, required this.client});

  /// 例 `http://localhost:8081`。末尾の `/` はなくてよい。
  final Uri baseUrl;
  final http.Client client;

  /// 歩いている間に待たせ続けないための上限。超えたら次の機会に取り直す。
  static const _timeout = Duration(seconds: 10);

  @override
  Future<List<Spot>> fetchCell(String cell) async {
    final url = baseUrl.resolve('/cells/$cell/spots');
    final res = await client.get(url).timeout(_timeout);
    if (res.statusCode != 200) {
      throw http.ClientException('マス目 $cell の取得に失敗(${res.statusCode})', url);
    }
    // 日本語を含むため、Content-Type に頼らず UTF-8 として読む
    final json = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    return (json['spots'] as List<dynamic>)
        .cast<Map<String, dynamic>>()
        .map(Spot.fromJson)
        .toList(growable: false);
  }
}

/// API を使わないときの代わり:同梱した調査用アセットをマス目ごとに切り出して返す。
class AssetSpotSource implements SpotSource {
  AssetSpotSource({AssetBundle? bundle}) : _bundle = bundle ?? rootBundle;

  final AssetBundle _bundle;

  /// 全エリアを一度だけ読み、マス目ごとに分けて持っておく。
  late final Future<Map<String, List<Spot>>> _byCell = _load();

  Future<Map<String, List<Spot>>> _load() async {
    final byCell = <String, List<Spot>>{};
    for (final area in SurveyArea.values) {
      final raw = await _bundle.loadString(area.assetPath);
      final json = jsonDecode(raw) as Map<String, dynamic>;
      for (final item in (json['spots'] as List<dynamic>)) {
        final spot = Spot.fromJson(item as Map<String, dynamic>);
        final cell = encodeGeohash(spot.position, precision: spotCellPrecision);
        byCell.putIfAbsent(cell, () => []).add(spot);
      }
    }
    return byCell;
  }

  @override
  Future<List<Spot>> fetchCell(String cell) async =>
      (await _byCell)[cell] ?? const [];
}

/// 必要なマス目のスポットを端末内 DB にそろえる。
class SpotSync {
  const SpotSync(this._repository, this._source);

  final SpotRepository _repository;
  final SpotSource _source;

  /// [cells] のうち、まだ取得していないマス目だけを取りに行く。
  ///
  /// 取得に失敗したマス目は飛ばし、端末内にあるデータだけで検索を続けさせる。
  /// 電波がないときに提案が止まらないようにするため(オフラインファースト)。
  Future<void> ensureCells(Set<String> cells) async {
    final missing = cells.difference(await _repository.fetchedCells(cells));
    for (final cell in missing) {
      final List<Spot> spots;
      try {
        spots = await _source.fetchCell(cell);
      } on Exception {
        continue;
      }
      await _repository.replaceCell(cell, spots);
    }
  }
}
