# 公開の Overpass API の応答の確認

アプリに頼まれたマス目のスポットを、サーバーが公開の Overpass API からその場で取れるかを確かめた。結果、公開サーバーは不安定で、自前の Overpass を立てることにした([ADR 0027](../adr/0027-fetch-spot-cells-on-demand-from-self-hosted-overpass.md))。

## 目的

1 マス(geohash 6 文字、約 600m × 1km)のスポットを、アプリが待てる時間(数秒〜30 秒)で取れるかを見る。

## 条件

- 日時: 2026-11-30(時刻は記録していない)。2026-12-03 14:12(日本時間)に 1 マスを追加で確認
- 場所: 開発用の Windows PC(自宅の回線)
- ツール: curl、Go の `overpass.Client`(`backend/internal/overpass/overpass.go`)
- 問い合わせ: 豊中駅を含むマス目(`xn0mfe`)の範囲
  - Go: 採用する全タグ(`BuildQuery`)
  - curl: overpass-api.de には喫茶だけ、ほかの 3 つには喫茶と公園のクエリ
- User-Agent: `sanpo-plus-api/0.1`

## 手順

```bash
# 状態の確認
curl -s -m 15 -A "sanpo-plus-api/0.1" https://overpass-api.de/api/status

# 小さいクエリを各サーバーに投げる(上限 40 秒)
# overpass-api.de には、同じ形で喫茶だけのクエリを上限 60 秒で別に投げた
for u in https://overpass.kumi.systems/api/interpreter \
         https://overpass.private.coffee/api/interpreter \
         https://maps.mail.ru/osm/tools/overpass/api/interpreter; do
  curl -s -m 40 -A "sanpo-plus-api/0.1" -o /dev/null -w "%{http_code} %{size_download}\n" \
    --data-urlencode 'data=[out:json][timeout:25][bbox:34.7783,135.4614,34.7838,135.4724];(nwr[amenity=cafe][name];nwr[leisure=park][name];);out center tags;' "$u"
done
```

## 結果

| サーバー | 結果 | かかった時間 |
|---|---|---|
| overpass-api.de(Go、全タグ、1 回目) | エラー(すぐ返った) | 約 1 秒 |
| overpass-api.de(Go、全タグ、2 回目) | 応答なし(`Client.Timeout`) | 30 秒 |
| overpass-api.de(`/api/status`) | `502`。「処理の枠がすべて埋まり、待ち行列もいっぱい」 | 約 1 秒 |
| overpass-api.de(curl、喫茶だけ) | `502` | 約 1 秒 |
| overpass.kumi.systems | 応答なし | 40 秒 |
| overpass.private.coffee | `504` | 34 秒 |
| maps.mail.ru | `200`(1,495 バイト) | 11 秒 |

overpass-api.de の `502` の本文には、次の案内があった。
- 「このサーバーはブラウザや人が操作するツール向け」
- 「自動化された利用や量の多い利用は、自前の Overpass を立ててほしい」

### 追加の確認(2026-12-03)

`overpass.Client.FetchCell` で、豊中駅のマス目 `xn0mfe` を全タグで 1 回ずつ問い合わせた(上限 60 秒。一時的なテストファイルで実行し、終わったら消した)。

| サーバー | 結果 | かかった時間 |
|---|---|---|
| overpass-api.de | `502` | 1.0 秒 |
| maps.mail.ru | 27 件(歴史 13、寺社・信仰 6、文化施設 3、喫茶 2、観光・文化財 2、公園・庭園 1) | 14.3 秒 |

同梱アセット(`toyonaka.json`)の同じマス目も 27 件だった。件数だけを比べ、ID の突き合わせはしていない。これで、クエリの文法とスポットへの変換が本物のデータで動くことを確かめた。自宅の Overpass での確認はまだ。

## 考察

- 4 つのうち、30 秒以内に応答が返ったのは 1 つだけで、それも 11 秒かかった。初めての場所でスポットが出るまでの時間として長く、出ないことも多くなる
- アプリの利用に応じて自動で問い合わせる使い方は、公開サーバーの案内に反する
- 1 回だけの確認なので、時間帯による違いは見ていない。ただ、方式を決めるには十分と判断し、自宅サーバーに関西の Overpass を立てることにした
