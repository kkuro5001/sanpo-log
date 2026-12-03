# 0030. スポットは、関西の PBF から必要な分を抜き出して DB に入れる

- 状態: 採用(未実装。計測から始める)。[0027](0027-fetch-spot-cells-on-demand-from-self-hosted-overpass.md) のうち、スポットのそろえ方と取得先を置き換える
- 日付: 2026-12-03

## 背景

[ADR 0027](0027-fetch-spot-cells-on-demand-from-self-hosted-overpass.md) では、自宅サーバーに関西の Overpass を立て、頼まれたマス目をその場で取ることにした。まだ起動しておらず、次の点から見直した。

- 使うタグは決まっていて([ADR 0007](0007-spot-category-definition.md))、自由に検索できる Overpass の強みをあまり使わない
- Overpass は差分で更新されるが、API は取得済みのマス目を取り直さないので、その利点が活きない
- 自宅サーバーのランナー用コンテナはメモリ 4GB・ディスク 30GB で、CI と分け合う。Web 版のビルドでメモリ不足になったこともある

自宅の Overpass も、元のデータは同じ Geofabrik の関西の PBF(約 340MB)である。

## 決定

**関西の PBF から、採用するタグの要素だけを抜き出し、PostgreSQL の `spots` に入れる。自宅の Overpass は立てない。**

- 抜き出しには `osmium` を使う。分類は `data/overpass_probe.py`・`data/to_asset.py` と同じにする
- 取り込んだ範囲のマス目は、0 件のものも `spot_cells` に記録する。記録しないと、0 件のマス目が 503 になる([ADR 0028](0028-do-not-query-overpass-unless-configured.md))
- ときどき取り込み直して更新する(頻度は未定)
- 作り込む前に、抜き出しの時間・メモリ・件数を測る

### サーバー全体の構成

- DB は、セルフホストした Supabase の PostgreSQL にまとめる([ADR 0011](0011-self-host-supabase.md) のまま)。PostGIS もそこで有効にし、別の DB は並べない
- 取り込みは、先に今の PostGIS(`compose.yaml` の `db`)で作り、あとで接続先を変える
- Supabase は、ランナー用のコンテナとは別の LXC か VM に置く。[公式の手順](https://supabase.com/docs/guides/self-hosting/docker)の目安(全部の部品を動かす場合)は、最小でメモリ 4GB・2 コア・SSD 40GB、推奨でメモリ 8GB 以上・4 コア以上・SSD 80GB 以上

```
Geofabrik の PBF →(ときどき)抜き出す → PostgreSQL(Supabase)→ Go API → アプリの端末内 DB
                                        Supabase Auth(ログイン)
```

### 0027 のうち、変えないもの

- アプリ側(調査エリアをなくし、起動時の現在地を中心に探す)
- 「その場で取る」コード(`backend/internal/service`・`overpass`)は、`OVERPASS_URL` がなければ動かないので当面残す。PBF の取り込みが動いたら、`deploy/overpass/` と合わせて消すかを決める

## 検討した選択肢

| 選択肢 | 良い点 | 悪い点 |
|---|---|---|
| **PBF から抜き出して DB に入れる(採用)** | 常に動かすものが増えない。初めての場所もすぐ返せる。入れ直せば全体が新しくなる | 取り込みの仕組みを作る。関西の外は出ない |
| 自宅の Overpass からその場で取る(0027) | API 側はできている。タグを自由に試せる | 常に動かすものが増える。初めての場所は待つ |
| マス目ごとの JSON ファイルを配る | DB も API も要らない | 軌跡の同期とログインには DB が要るので、結局 DB も動かす |
| アプリに同梱する | サーバーが要らない | アプリが大きくなる。更新にアプリの更新が要る |

## 結果

### 良くなること

- 関西なら、どこでもスポットを DB から返せるようになる見込み(未確認)

### 課題として残ること

- 抜き出しの時間・メモリ・件数は未計測
- way・relation の代表点は、Overpass の `center`(範囲の四角形の中心)と同じ計算にそろえる必要がある
- 取り込みの頻度と、OSM から消えたスポットの扱い
- Supabase を置く LXC・VM の大きさ(Proxmox 本体の空きを見て決める)
