# 0038. Android・iOS の地図を Google マップで描く(Web は OpenStreetMap のまま)

- 状態: 採用
- 日付: 2026-12-13

## 背景

地図はホーム画面・振り返り画面とも、flutter_map と OpenStreetMap の公式タイルで描いていた。利用者から、見慣れた Google マップの見た目にしたいという要望があった([features.md](../spec/features.md) の 6-1)。

Google Maps Platform の料金を確かめた(2026-12-11 時点の公式の料金ページ)。

- Maps SDK for Android / iOS(SKU「Maps SDK」): マップ ID を使わなければ、無料で回数の上限なし
- Maps JavaScript API(Web。SKU「Dynamic Maps」): 月 1 万回の読み込みまで無料。超えると 1,000 回あたり 7 ドル
- 2025 年 3 月から、毎月 200 ドル分の無料枠は、SKU ごとの月の無料回数に置き換わった
- 無料の範囲だけで使うときも、請求先アカウントと API キーが要る

Web 版(`sanpo.kkuro.com`)は誰でも開けるので、Google マップにすると回数に応じて料金がかかりうる。また別の API キー(ウェブサイトで制限したもの)が要る。

## 決定

**Android・iOS の地図は google_maps_flutter で Google マップを描く。Web とそれ以外は、今までどおり flutter_map と OpenStreetMap のタイルで描く。**

- 画面は「何を描くか」(線・円・丸い印・現在地・カメラを合わせる点)だけを共通の部品 `SanpoMap`(`frontend/lib/core/map/sanpo_map.dart`)に渡す。どちらの地図で描くかは部品の中で決める(`mapRendererProvider`)
- Google マップでは、時刻で色を変える線を今と同じく短い線に分けて描き、重ねる順は zIndex で決める。線の太さは端末のピクセルで決まるので、画面の倍率をかける。「始」「終」・滞在の番号・スポットの印は、同じ見た目の画像に描いて渡す。現在地は Google マップの青い点を使う
- マップ ID は使わない(使うと無料で上限なしの条件から外れる)
- API キーは Maps SDK for Android だけに使えるよう制限し、Android アプリ(パッケージ名と署名の SHA-1)で制限する。公開リポジトリに入れないよう、Git に入らない `frontend/android/local.properties` の `MAPS_API_KEY` から、ビルドのときに `AndroidManifest.xml` に入れる(なければ空のまま作り、地図が灰色になる)
- Google マップのロゴは隠してはいけないので、ホームでは提案のシートの高さ、振り返りでは凡例の高さだけ地図の内側を空ける
- テストでは地図を OSM に差し替えて、flutter_map のレイヤーの中身を確かめる。Google マップはテストの中では描けないので、線への変換などの計算だけを確かめる

## 検討した選択肢

| 選択肢 | 良い点 | 悪い点 |
|---|---|---|
| **Android・iOS は google_maps_flutter、Web は OSM のまま(採用)** | アプリは無料で上限なし。Google マップそのものの見た目 | 地図の作りが 2 つになる。印を画像にする手間 |
| Web も Google マップにする | どこでも同じ見た目 | 公開の Web 版で回数に応じた料金がかかりうる。別のキーが要る |
| flutter_map のまま、タイルだけ Map Tiles API にする | 今の描き方をそのまま使える | タイルは SKU が別で、無料の回数に上限がある。セッションの管理が要る |
| 今のまま(OSM のタイル) | 変更がない | 要望に応えられない。OSM の公式タイルにも利用規約上の制限がある |

## 結果

### 良くなること

- アプリの地図が Google マップの見た目になる(道・建物・駅・お店の表示)
- 画面が地図の種類に依存しなくなり、Web 版で Google マップにするときも部品の中だけを変えればよい

### 課題として残ること

- 実機(Pixel 9a)での見た目・線の太さ・印の大きさ・カメラの合わせ方の確認
- Google マップのお店のアイコンと sanpo+ のスポットの印が重なって見づらいときは、地図のスタイル(JSON)で Google のアイコンを消すか薄くする
- リリース用の署名を作ったら、その SHA-1 も API キーの制限に加える
- Web 版で Google マップにするかは、回数と料金を見て決める
