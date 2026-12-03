import 'dart:async';
import 'dart:convert';

import 'package:app/features/spots/spot.dart';
import 'package:app/features/spots/spot_sync.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

ApiSpotSource _source(MockClientHandler handler) => ApiSpotSource(
  baseUrl: Uri.parse('http://localhost:8081'),
  client: MockClient(handler),
);

void main() {
  test('マス目の URL を呼び、レスポンスをスポットとして読む', () async {
    late Uri requested;
    final source = _source((req) async {
      requested = req.url;
      // サーバー(backend/internal/handler/spot.go)と同じ形
      final body = jsonEncode({
        'spots': [
          {
            'id': 'n1',
            'name': '星乃珈琲店',
            'category': '喫茶',
            'lat': 34.7044665,
            'lon': 135.4969697,
            'isChain': true,
          },
          {
            'id': 'w2',
            'name': 'うめきた公園',
            'category': '公園・庭園',
            'lat': 34.7034592,
            'lon': 135.4924625,
            'tags': {'website': 'https://example.com'},
          },
        ],
      });
      return http.Response.bytes(utf8.encode(body), 200);
    });

    final spots = await source.fetchCell('xn0m7m');

    expect(requested.toString(), 'http://localhost:8081/cells/xn0m7m/spots');
    expect(spots.map((s) => s.name), ['星乃珈琲店', 'うめきた公園']);
    expect(spots.first.category, SpotCategory.cafe);
    expect(spots.first.isChain, isTrue);
    expect(spots.last.tags['website'], 'https://example.com');
  });

  test('Content-Type に charset がなくても日本語が化けない', () async {
    final source = _source(
      (_) async => http.Response.bytes(
        utf8.encode(
          '{"spots":[{"id":"n1","name":"瑞輪寺","category":"寺社・信仰",'
          '"lat":34.78,"lon":135.47}]}',
        ),
        200,
        headers: {'content-type': 'application/json'},
      ),
    );

    final spots = await source.fetchCell('xn0m7m');

    expect(spots.single.name, '瑞輪寺');
  });

  test('200 以外は例外にする(SpotSync がそのマス目を飛ばす)', () {
    final source = _source((_) async => http.Response('', 500));

    expect(source.fetchCell('xn0m7m'), throwsA(isA<http.ClientException>()));
  });

  test('応答が遅すぎるとタイムアウトの例外にする', () {
    fakeAsync((async) {
      final source = _source((_) => Completer<http.Response>().future);
      Object? error;
      source.fetchCell('xn0m7m').catchError((Object e) {
        error = e;
        return <Spot>[];
      });

      async.elapse(ApiSpotSource.timeout + const Duration(seconds: 1));

      expect(error, isA<TimeoutException>());
    });
  });
}
