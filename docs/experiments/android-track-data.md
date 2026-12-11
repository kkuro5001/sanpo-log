# Android 実機で記録した軌跡のデータ

Android 実機のアプリで散歩を 1 回記録し、端末内 DB に保存された軌跡(`tracks` / `track_points`)の型と数値の傾向を調べた記録。実機で記録した初めてのデータで、GPS ノイズの除去(logic.md 6)の閾値と、測位の設定(logic.md 5)を見直す材料にする。

**場所を特定できる値は載せない。** 座標・高度・geohash・記録した日時と時間帯・軌跡の ID・周辺のスポットの名前と件数は、調べるときにも出していない。

## 目的

- 保存された値の型が、定義(`frontend/lib/core/database/app_database.dart`、スキーマ v4)と [data-model.md](../spec/data-model.md) のとおりか確かめる
- 測位の間隔・精度・速度が、設定(`LocationAccuracy.high`、`distanceFilter` 5m、Android の測位間隔 5 秒)に対してどんな値になるか確かめる
- 高度・速度が null で保存される(端末が精度を返さない)ことがどれくらいあるか確かめる

## 条件

| 項目 | 内容 |
|---|---|
| 調べた日 | 2026-11-12 |
| 端末 | Pixel 9a(Android)。デバッグビルドのアプリ(`dev.sanpoplus.app` 1.0.0) |
| 記録 | アプリの「記録を始める」で散歩を 1 回(徒歩、約 17 分)。ほかに、開始してすぐ止めた記録が 1 件ある |
| 測位の設定 | `LocationAccuracy.high`、`distanceFilter` 5m、Android の測位間隔 5 秒(`frontend/lib/features/tracks/position_source.dart`) |
| ファイル | 端末の `app_flutter/sanpo.sqlite` と `-wal` / `-shm`。`data/private/android/` に置いた(コミットしない) |
| ツール | `data/inspect_tracks_db.py`。Python 3.13.3、標準ライブラリのみ |

## 手順

```bash
# 端末から DB を取り出す(デバッグビルドのアプリだけ run-as で読める)
cd data && mkdir -p private/android
for f in sanpo.sqlite sanpo.sqlite-wal sanpo.sqlite-shm; do
  adb exec-out run-as dev.sanpoplus.app cat app_flutter/$f > private/android/$f
done

# 型と数値の傾向を出す(座標・高度・日時・ID は出さない)
python -I inspect_tracks_db.py private/android/sanpo.sqlite
```

DB は WAL モードなので、`-wal` も一緒に取り出す。今回は記録のほとんどがまだ WAL 側にあり(本体 53KB、WAL 3.9MB)、本体だけでは記録が読めなかった。スクリプトは元のファイルを書き換えないよう、一時フォルダにコピーしてから開く。

## 結果

### DB 全体

| 項目 | 値 |
|---|---|
| `journal_mode` | `wal` |
| `user_version`(スキーマバージョン) | 4 |
| `integrity_check` | `ok` |
| 索引 | `spots_geohash`、`spots_lat_lon`、`track_points_time`、`track_points_track_time`(4 つともある) |

### 列の型

SQLite に実際に入っている型(`typeof()`)。軌跡のテーブルは、すべての行で宣言どおりの型だった。

| テーブル | 列 | 宣言 | 実際の型 | 備考 |
|---|---|---|---|---|
| `tracks`(2 行) | `id` | TEXT | text | |
| | `source` | TEXT | text | 2 件とも `appGps` |
| | `started_at` | INTEGER | integer | UNIX 秒(10 桁) |
| | `ended_at` | INTEGER | integer | null 可。今回は null なし |
| `track_points`(204 行) | `id` | INTEGER | integer | 自動採番。最大値 204 で、消えた点はない |
| | `track_id` | TEXT | text | |
| | `recorded_at` | INTEGER | integer | UNIX 秒(10 桁) |
| | `lat` / `lon` | REAL | real | 範囲外の値なし |
| | `accuracy` | REAL | real | |
| | `altitude` | REAL | real | null 可。今回は null なし |
| | `speed` | REAL | real | null 可。今回は null なし |

- **日時は INTEGER の UNIX 秒**で入っている。drift の `DateTimeColumn` の既定の保存形式で、ミリ秒ではない。data-model.md では型を `DATETIME` と書いているが、SQLite の列としては INTEGER になる
- bool(`spots.is_chain`)は INTEGER の 0/1、enum(`source`、`spots.category`)は名前の文字列で入っている

### 軌跡ごと

| 軌跡 | 点 | 長さ | 距離 |
|---|---|---|---|
| #1 | 1 | 0.2 分 | 0 m |
| #2 | 203 | 17.3 分 | 1,303 m |

#1 は記録を始めてすぐ止めたもので、散歩の記録は #2。距離は点どうしの距離(haversine)の合計。

### 点の値の傾向

#2 の点が中心(#1 の 1 点も含む)。

| 項目 | 件数 | 最小 | 中央値 | 90% | 99% | 最大 |
|---|---|---|---|---|---|---|
| 測位の間隔(秒) | 202 | 4.0 | 5.0 | 6.0 | 13.0 | 21.0 |
| 前の点からの距離(m) | 202 | 5.0 | 6.2 | 7.8 | 10.1 | 10.8 |
| `accuracy`(m) | 204 | 4.3 | 8.2 | 10.3 | 12.7 | 14.7 |
| `speed`(m/s) | 204 | 0.0 | 1.2 | 1.3 | 1.4 | 1.4 |

| 項目 | 件数 |
|---|---|
| `altitude` が null / 0 ちょうど | 0 / 0 |
| `speed` が null / 0 ちょうど | 0 / 0 |
| 同じ軌跡・同じ時刻の重複 | 0 |

## 考察

- **型は定義どおり**。drift の定義と DB の中身にずれはない。DB を直接読むとき(調査スクリプトや、今後サーバーへ送る処理の確認)は、日時が UNIX 秒であることに注意する
- **測位の間隔は設定どおり 5 秒**。前の点からの距離の最小がちょうど 5.0m で、`distanceFilter` が効いている。99% でも 13 秒で、記録が途切れた区間はなかった。最大の 21 秒は、立ち止まって 5m 動かなかった間と考えられる
- **点の間隔は約 6m**。logic.md 5 の見込み(徒歩で 7m ほど)に近い。道筋を描くには十分な細かさ
- **精度は良い**。`accuracy` の最大は 14.7m で、大きく外れた点はなかった。Google マップのタイムラインの生の測位(`rawSignals`)は中央値 23m、最大 76km だった([google-timeline-format.md](google-timeline-format.md))のに比べて、ずっとそろっている
- **速度は徒歩の値**。合計距離と長さから出した平均は 1.26m/s で、端末が返した `speed` の中央値 1.2m/s と合う
- **高度・速度は全点で取れた**。この端末と屋外の条件では、null になることはなかった
- **ノイズ除去の閾値はまだ決められない**。今回の記録には外れた点がなく、精度・速度で除外する点も出なかった。決めるには、ビルの谷間・地下・屋内に入るなど、精度が落ちる条件での記録が要る
- データは散歩 1 回分だけなので、傾向として扱うには回数を増やす必要がある

## 追記: ノイズ除去をかけた結果(2026-11-12)

GPS ノイズの除去(features.md 2-2、[ADR 0019](../adr/0019-clean-gps-noise-when-reading.md))を実装したあと、同じ DB の記録に `cleanTrack`(`frontend/lib/features/tracks/track_cleaner.dart`、閾値は既定値)をかけた。DB のコピーを読む一時的なテストを `flutter test` で動かし、件数と距離だけを出した(テストはコミットしていない)。

| 軌跡 | 保存した点 | 外した点 | 区間 | 間引き後の点 | 距離(そのまま) | 距離(外したあと・間引き前) | 距離(間引き後) |
|---|---|---|---|---|---|---|---|
| #1 | 1 | 0 | 1 | 1 | 0 m | 0 m | 0 m |
| #2 | 203 | 0 | 1 | 43 | 1,294 m | 1,294 m | 1,287 m |

- 精度・速さで外れた点も、途切れで分かれた区間もなかった。上の結果(精度最大 14.7m、速度最大 1.4m/s、間隔最大 21 秒)のとおり
- 間引きで点は約 2 割になり、距離は 0.5% 短くなった(角が少し削れた分)
- 距離(そのまま)が上の表の 1,303m と違うのは、計算の方法の違い(アプリは latlong2 の `Distance`、スクリプトは haversine)

## 追記: 滞在の検出をかけた結果(2026-11-12)

滞在の検出(features.md 2-3、[ADR 0021](../adr/0021-detect-stays-from-gaps-and-radius.md))を実装したあと、同じ記録に `detectStays`(`frontend/lib/features/tracks/stay_detector.dart`)をかけた。ノイズ除去のときと同じく一時的なテストで動かし、数と長さだけを出した。

| 軌跡 | 点 | 滞在(5 分以上、既定) | 滞在(1 分以上にした場合) |
|---|---|---|---|
| #1 | 1 | 0 | 0 |
| #2 | 203 | 0 | 0 |

ずっと歩いていた記録(点の間は最大 21 秒)なので、滞在がないのは妥当。立ち止まり・屋内に入ったことのある記録はまだない。

## 追記: 「常に許可」の有無で記録がどう変わるか(2026-12-11)

常に記録するようにしたあと([ADR 0026](../adr/0026-record-always-with-quiet-notification.md))、振り返りの再生で線が出なかった。端末内 DB を取り出して調べた。手順は上と同じで、出したのは統計と、点と点の間の秒数・距離・精度の並びだけ(座標・日時は出していない)。

### 条件

- 端末: Pixel 9a。アプリはデバッグビルド
- 位置情報の権限: 「アプリの使用中のみ許可」(`ACCESS_FINE_LOCATION` あり、`ACCESS_BACKGROUND_LOCATION` なし)と、「常に許可」(両方あり)の 2 つ
- 記録は通知を出したフォアグラウンドサービスで、画面を消して歩いた

### 結果

| 項目 | 「使用中のみ」(一日中の記録 3 本など、2,023 点) | 「常に許可」(19 分の散歩、90 点) |
|---|---|---|
| 点の間隔(中央値) | 180 秒(90% が 182 秒以内) | 5 秒(90% が 14 秒以内) |
| 精度(中央値) | 100 m(99% が 400 m 以内) | 8.1 m(90% が 12.2 m 以内) |
| 精度 30 m 以内の点 | 13〜14% | 100% |
| 速さが取れた点 | 2,023 点中 233 点 | 90 点すべて |

「常に許可」では、点と点の間はほとんどが 5 m 前後・5 秒前後で、設定(`distanceFilter` 5 m、測位間隔 5 秒)どおりだった。2 分ほど空いた間が数か所あったが、どれも数 m しか動いていない(立ち止まっていた)。

あわせて、`adb install -r` でアプリを上書きしたあと、アプリを開くまでの約 23 時間、点が 1 つも記録されていなかった。上書きでアプリと記録のサービスが止まり、今の作りではアプリを開くまで再開しない。

### 考察

- **「使用中のみ」では、画面を消している間、Android が位置を約 3 分に 1 回、粗い精度(100 m ほど。GPS ではない測位)でしか渡さない。** フォアグラウンドサービスで記録していても同じだった。精度 30 m より悪い点はノイズとして外すので([ADR 0019](../adr/0019-clean-gps-noise-when-reading.md))、線がほとんどできなかった
- 常に記録する作りでは、「常に許可」は事実上必須。許可がないことを利用者に知らせる必要がある
- アプリを更新すると記録が止まる。更新のあとに自動で記録を再開する必要がある
- 間隔の 3 分は、点が来なければ控えめな測位に切り替える時間(`RecordingSession.defaultIdleAfter`)とも一致する。「常に許可」で直ったので、主な原因は権限と考えているが、切り替えの影響は切り分けていない
