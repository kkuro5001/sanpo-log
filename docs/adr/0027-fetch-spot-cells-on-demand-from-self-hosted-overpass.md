# 0027. まだ取得していないマス目のスポットを、サーバーが自宅の Overpass からその場で取る

- 状態: 一部廃止(スポットのそろえ方と取得先は [ADR 0030](0030-import-spots-from-kansai-pbf.md) で置き換え。アプリ側の決定は有効)
- 日付: 2026-11-30

## 背景

スポットは、梅田・豊中・千里中央の半径 1km 分しか出なかった。理由は 2 つある。

- サーバーの DB とアプリの同梱アセットには、`data/overpass_probe.py` を手で実行して取った 3 か所分しか入っていない
- アプリは調査エリア(`SurveyArea`)を選ぶ作りで、現在地がエリアの外だとエリアの中心に寄せていた

マス目(geohash 6 文字)単位で取りに行く仕組み(`GET /cells/{geohash}/spots`、[ADR 0008](0008-search-spots-on-device-by-geohash-cells.md))はすでにある。足りないのは、頼まれたマス目のスポットをサーバーが持っていないときの取り方である。

最初は公開の Overpass API からその場で取るつもりだったが、試したところ不安定だった([experiments/public-overpass-availability.md](../experiments/public-overpass-availability.md))。既定の overpass-api.de は満員で `502` を返し、「自動化された利用は自前の Overpass を立ててほしい」と案内していた。ほかの公開サーバーも、応答なしや `504`、成功しても 11 秒かかった。

## 決定

**アプリに頼まれたマス目をサーバーがまだ持っていなければ、その場で Overpass API から取得して DB に保存してから返す。取得先の Overpass は、関西の OSM データで自宅サーバーに立てる。アプリは調査エリアをなくし、現在地のマス目を取りに行く。**

### サーバー(`backend/`)

- 取得済みのマス目を `spot_cells` に記録する(`backend/db/init/002_spot_cells.sql`)。スポットが 0 件のマス目も記録し、何度も取りに行かない
- `service.SpotService`(`backend/internal/service/spot.go`)の流れ
  - `spot_cells` にあるマス目は、DB から返す
  - ないマス目は、`overpass.Client`(`backend/internal/overpass/overpass.go`)で取得してから返す。マス目の範囲(`[bbox]`)で問い合わせ、`ReplaceCell` で入れ替えて記録してから DB から返す
- 採用するタグとカテゴリの振り分けは、`data/overpass_probe.py`・`data/to_asset.py` と同じにする([ADR 0007](0007-spot-category-definition.md))
  - way・relation は代表点(center)で位置を決め、代表点がマス目の外にあるものは、隣のマス目のほうで扱う
- 同じマス目を同時に頼まれても、Overpass への問い合わせは 1 回にまとめる。Overpass への問い合わせは同時に 1 本までにする
- 取得は、頼んだリクエストとは別の期限(30 秒)で行う。アプリが待ちきれずに切っても取得は続け、次に頼まれたときは DB から返す
- 取得に失敗したら 503 を返し、取得済みにはしない。アプリは失敗したマス目を飛ばし([ADR 0008](0008-search-spots-on-device-by-geohash-cells.md))、あとで取り直す
- 取得先は環境変数 `OVERPASS_URL`。既定は公開の Overpass API で、自宅の Overpass を使うときに指定する
- サーバーの `WriteTimeout` は取得の上限より長い 35 秒にした。アプリ(`ApiSpotSource`)の待つ上限も 10 秒から 35 秒にした

### 自宅の Overpass(`deploy/overpass/compose.yaml`)

- イメージは `wiktorn/overpass-api`(`OVERPASS_MODE=init`)
- データは Geofabrik の関西の抽出データ(`kansai-latest.osm.pbf`、約 340MB)。osm.bz2 に変換してから DB を作る
- 1 時間ごとに Geofabrik の差分で更新する
- area(地名の範囲で探す機能)は使わないので作らない
- インターネットには公開しない(ルーターのポートは開けない)。開発中は、PC の `docker compose` の API から Tailscale・LAN 経由で呼ぶ

### アプリ(`frontend/`)

- `SurveyArea`(`survey_area.dart`)と、地図の画面のエリア選択・「調査範囲外」の注意書きを消した
- スポットを探す中心(`mapCenterProvider`)は、起動時の現在地にした。現在地が取れなければ `fallbackMapCenter`(梅田駅の付近)を使う
- API を指定しないときの同梱アセット(`AssetSpotSource`)は、テストと、API なしで画面を確かめるための予備として残す

## 検討した選択肢

### スポットをどうそろえるか

| 選択肢 | 良い点 | 悪い点 |
|---|---|---|
| **頼まれたマス目をその場で取る(採用)** | 使われた場所だけを取るので、DB が小さい。どの地域にも同じ仕組みで広げられる | 初めてのマス目は取得を待つ(自宅の Overpass で数秒の見込み、未計測) |
| 地域の抽出データ(PBF)を定期的に一括で取り込む | 応答が速い。外部の API に頼らない | 取り込みの仕組み(osmium と変換・投入)を別に作る。地域の全体を DB に持つ |
| 今までどおり手で取得して投入する | 作るものがない | 調べた場所しか出ない |

### 取得先の Overpass

| 選択肢 | 良い点 | 悪い点 |
|---|---|---|
| **自宅サーバーに関西の Overpass を立てる(採用)** | 公開サーバーの混雑・利用制限に左右されない。差分で自動で新しくなる | 自宅サーバーのディスク(数 GB〜)とメモリを使う。関西の外は出ない |
| 公開の Overpass API | 立てるものがない。世界中が出る | 混雑で受け付けないことが多い。自動化された利用は控えるよう案内されている |
| 公開のサーバーを複数、順に試す | 立てるものがない | 不安定さは残り、利用の方針にも反する |

### 地図の中心

| 選択肢 | 良い点 | 悪い点 |
|---|---|---|
| **起動時の現在地(採用)** | 今までの作り(起動時に一度だけ決める)と同じで、変える範囲が小さい | 歩いて離れても、スポットを探す中心は動かない |
| 歩いて変わる現在地(`livePositionProvider`) | 歩くと提案が変わる | 5m ごとに検索し直す。進行方向の先読み(features 1-6・3-4)と一緒に考えたい |

## 結果

### 良くなること

- 自宅の Overpass にある範囲(関西)なら、どこにいてもスポットが出る
- 一度取得したマス目は DB から返すので、2 回目からは Overpass に行かない
- 公開の Overpass に問い合わせるのは、`OVERPASS_URL` を指定しないときだけになる

### 課題として残ること

- **関西の外は 0 件のマス目として記録され、出ないまま残る。** 地域を広げたら `DELETE FROM spot_cells WHERE spot_count = 0` で記録を消して取り直させる
- サーバーの取得済みのマス目は更新しない(鮮度)。アプリ側も同じ([data-model.md](../spec/data-model.md) の「スポットキャッシュの鮮度と容量」)
- 既にある DB には `002_spot_cells.sql` を手で流す必要がある(`docker-entrypoint-initdb.d` は初回しか動かない)。今まで投入した 3 か所のスポットは `spot_cells` にないので、初めて頼まれたときに Overpass から取り直す
- Overpass のイメージは `latest` のまま。動くことを確かめたら、そのときの版に固定する
- Geofabrik の差分の URL(`kansai/updates/`)で更新が回るかは、まだ確かめていない
- 自宅の Overpass のディスク・メモリの使用量と、1 マスの取得にかかる時間は未計測
- API・DB はまだ PC で動かしている。自宅サーバーに移す(`deploy/` の残り)のは次の作業
- スポットを探す中心は、歩いても動かない
