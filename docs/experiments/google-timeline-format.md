# Google マップのタイムラインの書き出し形式

Android の Google マップから書き出したタイムラインの JSON がどんな形式で、どれくらいの細かさの軌跡が入っているかを調べた記録。タイムラインの取り込み(features.md 2-7)の設計に使う。

## 目的

- 書き出したファイルの形式(キーの構造・型)を確かめる。形式は公式に説明されていない([ADR 0012](../adr/0012-store-tracks-on-device-and-sync-to-supabase.md))
- 散歩の振り返りに使えるだけの細かさの軌跡が入っているかを確かめる
- 取り込むもの・捨てるものを決める材料にする

## 条件

| 項目 | 内容 |
|---|---|
| 日付 | 2026-11-06 |
| 書き出し元 | Android の Google マップ(設定 → 位置情報 → 位置情報サービス → タイムライン → エクスポート) |
| ファイル | `Timeline.json`、39.9 MB。`data/private/` に置いた(コミットしない) |
| 記録の期間 | 2026-08-07 〜 2026-11-05(91 日分) |
| ツール | `data/inspect_timeline.py`(キーの構造)、`data/timeline_stats.py`(数値の傾向)。Python 3.13.3、標準ライブラリのみ |

## 手順

```bash
cd data
python inspect_timeline.py private/Timeline.json --values   # キーの構造と、定数の値
python -I timeline_stats.py private/Timeline.json           # 点の間隔・区間の長さなど
```

どちらも座標・場所の ID・個々の時刻は出さない。

## 結果

### 全体の構造

形式は**端末から書き出した `semanticSegments` 形式**だった。最上位のキーは 3 つ。

| キー | 中身 | 件数 |
|---|---|---|
| `semanticSegments` | 滞在・移動・軌跡の区間。期間全体 | 1,823 区間 |
| `rawSignals` | 生の測位・行動認識・Wi-Fi スキャン。**直近 30 日分だけ**(2026-10-06 〜 11-05) | 44,892 件 |
| `userLocationProfile` | 推定した自宅・職場、よく行く場所、通勤の傾向 | — |

`semanticSegments` の 1 区間は、次の 3 種類のどれか 1 つを持つ。

| 種類 | 件数 | 持っているもの |
|---|---|---|
| `visit` | 568 | 滞在。`topCandidate.placeId`・`placeLocation.latLng`・`semanticType`・`probability`・`hierarchyLevel` |
| `activity` | 587 | 移動。`start.latLng`・`end.latLng`・`distanceMeters`・`topCandidate.type`(移動手段)・`probability` |
| `timelinePath` | 668 | 軌跡の点の列。各点は `point`(座標)と `time` |

すべての区間に `startTime` / `endTime` がある。

### 値の書き方

| 項目 | 書き方 |
|---|---|
| 日時 | `2026-08-07T09:00:00.000+09:00` の形(UTC からのずれ付き)。今回は全区間 `+09:00` |
| 座標 | 文字列 `"34.7012345°, 135.4987654°"`(緯度, 経度。度の記号付き)。数値ではないので変換が要る |
| UTC オフセット(分) | `startTimeTimezoneUtcOffsetMinutes` などは `visit` と `activity` にだけあり、`timelinePath` にはない。日時の文字列にずれが入っているので、取り込みには使わなくてよい |
| 並び順 | 区間は `startTime` の昇順 |

移動手段(`activity.topCandidate.type`)の値: `WALKING`(309)、`IN_TRAIN`(138)、`IN_PASSENGER_VEHICLE`(127)、`IN_SUBWAY`(9)、`IN_BUS`(2)、`RUNNING`(1)、`IN_TRAM`(1)。

滞在の種類(`visit.topCandidate.semanticType`)の値: `UNKNOWN`(522)、`INFERRED_HOME`(31)、`INFERRED_WORK`(15)。

**場所の名前は入っていない**。入っているのは Google の `placeId` と座標だけ。

### 数値の傾向

| 項目 | 件数 | 最小 | 中央値 | 90% | 最大 |
|---|---|---|---|---|---|
| `timelinePath` 1 区間の長さ(分) | 668 | 120 | 120 | 120 | 120 |
| `timelinePath` 1 区間の点の数 | 668 | 1 | 10 | 16 | 32 |
| `timelinePath` の点の間隔(秒) | 5,933 | 0 | 420 | 780 | 5,760 |
| `activity` の長さ(分) | 587 | 0.7 | 10.6 | 22.9 | 167.6 |
| `WALKING` の距離(m) | 309 | 0 | 403 | 1,051 | 2,541 |
| `WALKING` の長さ(分) | 309 | 0.7 | 8.0 | 19.9 | 135.0 |
| `visit` の長さ(分) | 568 | 1.0 | 41.3 | 811.8 | 5,163.3 |
| `rawSignals` の測位の精度(m) | 12,802 | 3 | 23 | 100 | 76,245 |

- `timelinePath` はちょうど **2 時間ごとの枠**で区切られている。`activity` の区間とは別に作られていて、どの `activity` にも時間が重なる `timelinePath` があった(587 / 587)。点の時刻はすべて枠の中に入っていた
- `visit` には `hierarchyLevel` が 0(431 件)と 1(137 件)がある。時間が重なる `visit` の組が 85 あった(隣り合う区間で数えた)。施設の中の店のように、入れ子の滞在を両方持っていると考えられる
- 確からしさ(`probability`)の中央値は、`activity` が 0.9、`visit` が 0.8 だった。最小はどちらも 0.4
- `rawSignals` の測位を入手元ごとに見ると、精度の中央値は `WIFI_ONLY` 18m、`WIFI` 25m、`GPS` 100m、`CELL` 100m だった。件数は `WIFI` が 8,179、`WIFI_ONLY` が 3,610、`GPS` が 746

## 考察

### 散歩の軌跡としては粗い
`timelinePath` の点の間隔は中央値で 7 分、90% で 13 分ある。一方、散歩(`WALKING`)は中央値 8 分・403m しかない。**1 回の散歩に含まれる点は 1〜2 個**ということになる。描けるのは、どこを通ったかではなく「出発地と到着地を結んだ線」程度になる。

`rawSignals` は点が細かいが、直近 30 日分しかない。精度も中央値 23m で、大きく外れる点がある(最大 76km)。

直近 30 日の散歩(`WALKING`)142 回について、散歩中の時間に入っている点の数を数えた(`timeline_stats.py` の最後の出力)。

| 点の入手元 | 1 回の散歩の点の数(中央値) | 点が 0 個の散歩 |
|---|---|---|
| `timelinePath` | 2 | 11 / 142 |
| `rawSignals` の測位 | 7(1 分あたり約 0.9 点) | 0 / 142 |

`rawSignals` なら 1 分に 1 点ほどあり、大まかな道筋はたどれる。それでも、角を曲がったかどうかまでわかる細かさではない。

このことから、次のように役割を分けるのがよいと考える。

- **タイムラインの取り込み**: 過去の「どこに滞在したか」(`visit`)と「どこからどこへ歩いたか」(`activity`)を振り返るのに使う
- **アプリでの GPS 記録(2-1)**: 道筋まで残すのに使う

`rawSignals` の取り込みは、ノイズ除去(2-2)を作ってから改めて判断する。

### 取り込みで決めること(未決定)
- `visit` が入れ子になっている分をどう扱うか。`hierarchyLevel` 0 だけを使うと重なりは消えそうだが、まだ確かめていない
- `timelinePath` の点を、時刻で `activity` の区間に割り当てるか。2 時間の枠をそのまま区間にすると、移動していない時間まで含んでしまう
- 場所の名前をどう出すか。`placeId` から名前を引くには Google Places API が要る。座標で自前のスポット(OSM)と近いものを結び付ける方法もある
- 確からしさが低い区間(0.4 など)を捨てるかどうか

### 取り込まないもの
次のものは軌跡の振り返りに要らず、扱いに注意が要る情報なので、取り込まずに捨てる。

- `rawSignals[].wifiScan`: 周囲の Wi-Fi 機器の MAC アドレス
- `userLocationProfile`: 推定した自宅・職場、通勤の時刻

ただし `semanticType` の `INFERRED_HOME` は、プライバシーゾーン(4-2)の初期値の候補として使えるかもしれない。

## 再現に使ったもの

- `data/inspect_timeline.py`: キーの構造と、定数の値を出す
- `data/timeline_stats.py`: この記録の「数値の傾向」の表を出す
