# 機能一覧と優先度

最終更新: 2026-12-14

優先度は MoSCoW で表す。

- **Must**: これがないと「散歩中に寄り道を提案するアプリ」として成立しない
- **Should**: 体験の核だが、Must が動いてから着手する
- **Could**: 余力があれば
- **Won't**: 今回のスコープ外

状態は ⬜ 未着手 / 🟨 着手中 / ✅ 完了。

---

## 1. スポット提案

| # | 機能 | 優先度 | 状態 | 備考 |
|---|---|---|---|---|
| 1-1 | 現在地周辺のスポットを地図に表示 | Must | ✅ | 起動時の現在地(取れなければ梅田駅の付近、`fallbackMapCenter`)を中心に探す。調査エリアの選択はなくした([ADR 0027](../adr/0027-fetch-spot-cells-on-demand-from-self-hosted-overpass.md))。歩いても中心は動かない |
| 1-2 | スポットの詳細表示 | Must | ✅ | カテゴリ・距離・OSM 補助タグ |
| 1-3 | 提案半径の調整 | Should | ✅ | 100m〜2000m |
| 1-4 | カテゴリによる絞り込み | Should | ✅ | 調査目的の暫定 UI |
| 1-5 | サーバーからのスポット取得 | Must | ✅ | API `GET /cells/{geohash}/spots`(`backend/internal/handler/spot.go`)から `ApiSpotSource`(`frontend/lib/features/spots/spot_sync.dart`)で取得。`--dart-define=SANPO_API_BASE_URL` を指定しないときは同梱アセット(梅田・豊中・千里中央の半径 1km)から取り込む。まだ取得していないマス目はサーバーが待つので、待つ上限は 35 秒 |
| 1-6 | 進行方向の少し先にあるスポットを優先 | Must | ⬜ | [logic.md](logic.md) 参照 |
| 1-7 | スポットに近づいたら通知 | Should | ⬜ | ポケットに入れたまま使えること |
| 1-8 | 「定番寄り〜穴場寄り」の調整 | Should | ⬜ | 知名度スコアが前提。[ADR 0007](../adr/0007-spot-category-definition.md) の課題を参照 |
| 1-9 | 気分タグ(静か・景色・歴史)で絞り込み | Could | ⬜ | エリアによって選べるタグが変わる問題あり |
| 1-10 | 向いている方向のスポットだけを表示するかの切り替え | Must | 🟨 | 地図の右下の「向いている方向だけ」ボタン(オン/オフ、初期はオフ)で切り替える。向きは端末のコンパスで取り、立っている場所から左右 45 度に入るスポットだけを地図・一覧・件数に出す。30m 未満のものは向きに関係なく出す。地図には扇の両端を破線で描き、オンにしたら向き(「北東」など)を SnackBar で知らせる。コンパスがない端末と Web ではそう知らせてオフに戻す([ADR 0041](../adr/0041-filter-spots-by-compass-heading.md)、`frontend/lib/features/spots/facing.dart`)。Pixel 9a でオンにすると表示が絞られることは確かめた(2026-12-14)。スマホを回したときの追従はまだ。1-6(進行方向の優先)とは向きの求め方が別になった |
| 1-11 | おすすめのスポットを 1 つだけ提案するボタン | Must | ✅ | 地図の右下の「おすすめ 1 つ」ボタン(サイコロ、オン/オフ)。オンにすると、いま出しているスポット(半径・すべての絞り込みを通ったもの)からランダムに 1 つ選び、地図と一覧をその 1 つだけにして詳細を開く。オフですべてに戻る。一覧の見出しと詳細の「別の場所にする」で選び直せる(直前と同じものは選ばない)([ADR 0042](../adr/0042-pick-one-spot-at-random-from-shown.md)、`recommendationProvider`)。Pixel 9a で、オン/オフ・詳細・「別の場所にする」を確かめた(2026-12-14) |
| 1-12 | 「行った」スポットの記録と、行ったことがない所だけの表示 | Should | ✅ | スポットの詳細の「行った」ボタンで記録し、もう一度押すと取り消す。提案一覧の「行ったことがない所だけ」チップをオンにすると、行った所を地図と一覧から外す。行った所は地図の印を薄くしてチェックにし、一覧に「行った」と出す。記録は端末の `visited_spots` に持つ([ADR 0040](../adr/0040-keep-visited-spots-in-separate-table.md)、`frontend/lib/features/spots/visited_spot_repository.dart`)。軌跡や滞在から自動で付けることはしていない |

## 2. 軌跡の記録と振り返り

| # | 機能 | 優先度 | 状態 | 備考 |
|---|---|---|---|---|
| 2-1 | バックグラウンドでの軌跡記録 | Must | 🟨 | 軌跡の本筋([ADR 0014](../adr/0014-record-walks-with-in-app-gps.md))。常に記録する。アプリを開いたときに記録していなければ自動で始め、ボタンでは止めない([ADR 0026](../adr/0026-record-always-with-quiet-notification.md))。3 分動かなければ測位を控えめにし、日が変わったら軌跡を分ける。測位した点はそのまま端末内 DB に保存する([ADR 0015](../adr/0015-save-raw-gps-points-on-manual-start.md)、`frontend/lib/features/tracks/`)。Android は記録をフォアグラウンドサービスの裏の処理で動かすので、アプリを閉じても終えるまで続く。通知は重要度を最小にして目立たなくし、止めるボタンは出さない([ADR 0018](../adr/0018-keep-recording-after-app-closed-on-android.md)・0026)。iOS はアプリを閉じると止まる。Android 実機で、アプリを閉じたあとも軌跡が保存されることを確かめた(2026-11-10)。位置情報が「常に許可」なら、端末の再起動・アプリの更新のあとも裏から記録を再開する。「使用中のみ」では、画面を消している間は点が約 3 分おき・精度 100 m ほどになり線にならないので(実機で確認)、地図画面に「画面を消すと記録が粗くなります」の警告を出して申請する([ADR 0037](../adr/0037-warn-when-location-is-not-always-allowed.md)、`background_location.dart`)。「常に許可」で、アプリの更新のあとに裏から再開することは実機で確かめた(2026-12-11)。記録中に測位が止まっても(位置情報を一瞬オフにしたなど)記録を終えず、30 秒〜5 分の間を空けて測位をやり直す([ADR 0039](../adr/0039-retry-location-instead-of-ending-recording.md))。記録を始めるときに裏のサービスがもう動いていたら(アプリの更新の直後に開いて、裏からの起動と重なったときなど)、サービスを止めずに裏の処理を作り直し、新しい軌跡に記録させる(`background_recording.dart`)。端末の再起動のあとの再開と、一日中記録したときの電池の計測は未着手 |
| 2-2 | GPS ノイズの除去 | Must | ✅ | 精度・速さによる除外、途切れでの分割、Douglas-Peucker。読むときに行う([ADR 0019](../adr/0019-clean-gps-noise-when-reading.md)、`frontend/lib/features/tracks/track_cleaner.dart`)。電車・新幹線などに乗った区間は消さずに「乗り物の区間」として分け、地図に破線で描く([ADR 0024](../adr/0024-split-vehicle-sections-from-walks.md))。閾値は暫定で、精度が落ちる条件や乗り物に乗った記録で見直す |
| 2-3 | 滞在の自動検出 | Should | ✅ | 半径 40m に 5 分以上。点が出なかった時間も含める([ADR 0021](../adr/0021-detect-stays-from-gaps-and-radius.md)、`frontend/lib/features/tracks/stay_detector.dart`)。振り返りの地図に番号で出す。閾値は暫定 |
| 2-4 | 一日の軌跡を時間グラデーションで表示 | Should | ✅ | 日付と時間の範囲を選んで、その範囲の軌跡を地図に線で描く([ADR 0017](../adr/0017-select-history-by-day-and-time-range.md)、`frontend/lib/features/history/`)。線はノイズを除いた点で描き(2-2)、測位した時刻で色を変える([ADR 0020](../adr/0020-color-history-lines-by-time.md)、`time_gradient.dart`)。線は測位した時刻の順に伸びていくように再生する(歩いた時間に比例、倍速あり。[ADR 0023](../adr/0023-replay-history-lines-in-time-order.md)、`replay.dart`)。再生は精度の悪い点も含めたすべての点を時刻の順につなぎ、薄い線で描く([ADR 0036](../adr/0036-replay-with-all-recorded-points.md)) |
| 2-5 | 立ち寄った場所を番号と時刻つきで表示 | Should | ⬜ | 地図に番号を出すところまでは 2-3 で作った。時刻の一覧と、近くのスポットとの対応はまだ |
| 2-6 | 歩いたエリアの「制覇率」 | Could | ⬜ | |
| 2-7 | Google マップのタイムラインの取り込み | Could | 🟨 | Android で書き出した JSON を読み込む。元のファイルは残さず、変換して保存する([ADR 0012](../adr/0012-store-tracks-on-device-and-sync-to-supabase.md))。形式の調査は済み([experiments/google-timeline-format.md](../experiments/google-timeline-format.md))。点が粗く道筋は描けないため、寄った場所と移動の出発・到着に絞り、後回しにする([ADR 0014](../adr/0014-record-walks-with-in-app-gps.md))。取り込み処理は未実装 |
| 2-8 | 記録した散歩の一覧 | Should | ✅ | 振り返りの画面に、選んだ日の散歩を時刻・歩いた時間・距離・点の数つきで出す。タップすると時間の範囲をその散歩に合わせる(`frontend/lib/features/history/`)。距離はノイズを除いた歩いた線の長さ(乗り物の区間は含めない) |

## 3. 通信

| # | 機能 | 優先度 | 状態 | 備考 |
|---|---|---|---|---|
| 3-1 | 画面は常にローカル DB を読む | Must | 🟨 | [ADR 0003](../adr/0003-offline-first.md)。スポットは API から受け取って drift に保存し、画面は drift から読む。軌跡などの記録は未実装 |
| 3-2 | 送信待ちキュー(アウトボックス)と冪等な再送 | Must | ⬜ | |
| 3-3 | スポットの差分同期 | Should | ⬜ | |
| 3-4 | 進行方向の先読み | Should | ⬜ | geohash のマス目単位。マス目単位の取り込みは実装済み |
| 3-7 | スポットキャッシュの鮮度・容量の管理 | Should | ⬜ | [data-model.md](data-model.md#スポットキャッシュの鮮度と容量未対応) |
| 3-5 | HTTP/3(QUIC)での通信 | Should | ⬜ | [ADR 0005](../adr/0005-terminate-http3-at-cloudflare.md) |
| 3-6 | HTTP/1.1 と HTTP/3 の切り替え | Should | ⬜ | 比較実験のため |
| 3-8 | 軌跡・滞在のサーバー同期 | Should | ⬜ | 端末を正とし、セルフホストした Supabase に送る([ADR 0011](../adr/0011-self-host-supabase.md)・[0012](../adr/0012-store-tracks-on-device-and-sync-to-supabase.md)) |

## 4. プライバシー

| # | 機能 | 優先度 | 状態 | 備考 |
|---|---|---|---|---|
| 4-1 | ログイン不要の匿名利用 | Must | ⬜ | ログインしなくても地図・提案・タイムラインの取り込み・振り返りは端末だけで使える。ログインは軌跡をサーバーに同期するときだけ求める(4-5) |
| 4-5 | ログイン(メールアドレス + パスワード) | Should | ⬜ | Supabase Auth([ADR 0013](../adr/0013-email-password-login-with-supabase-auth.md))。同期を使うときだけ。設定画面から行う。ログイン前に端末に保存した軌跡も、ログイン後に送る |
| 4-2 | プライバシーゾーン(自宅周辺の除外) | Must | ⬜ | 記録と表示の両方から外す |
| 4-3 | 履歴の削除 | Must | ✅ | 振り返り画面の一覧から、散歩 1 回ごとに確かめて点ごと消す。記録中の散歩は消せない([ADR 0022](../adr/0022-delete-finished-walks-from-history.md))。日付ごと・すべてをまとめて消す操作は設定画面と一緒に作る。同期を作るときは、消したことをサーバーにも伝える |

## 5. スポットデータの収集(アプリ外)

| # | 機能 | 優先度 | 状態 | 備考 |
|---|---|---|---|---|
| 5-1 | Overpass API からの取得 | Must | ✅ | `data/overpass_probe.py` |
| 5-2 | 提案に使える形への変換 | Must | ✅ | `data/to_asset.py` |
| 5-3 | DB への投入バッチ | Must | 🟨 | 調査用アセットの投入(`data/import_spots.py`、compose の seed)はある。それ以外の場所は、関西の PBF から抜き出して投入する予定([ADR 0030](../adr/0030-import-spots-from-kansai-pbf.md)。投入は `data/import_spots.py --region`、[ADR 0032](../adr/0032-mark-region-cells-and-delete-missing-spots.md)。PC の DB で確かめた。アプリでの表示と自宅サーバーは未確認)。抜き出しは `data/pbf_probe.py` で試し、62,561 件が取れた([実験](../experiments/kansai-pbf-extraction.md)) |
| 5-4 | Foursquare / Wikipedia / 自治体データとの統合 | Should | ⬜ | 重複排除が必要 |
| 5-5 | 知名度スコアの算出 | Should | ⬜ | Wikipedia 閲覧数だけでは足りない(後述) |
| 5-6 | データ更新の自動化 | Could | ⬜ | PBF をときどき取り込み直す予定([ADR 0030](../adr/0030-import-spots-from-kansai-pbf.md)、未実装) |
| 5-7 | まだ取得していないマス目をサーバーがその場で取る | Must | 🟨 | API が Overpass から取得して DB に保存してから返す(`backend/internal/service/spot.go`・`backend/internal/overpass/overpass.go`、[ADR 0027](../adr/0027-fetch-spot-cells-on-demand-from-self-hosted-overpass.md))。取得先は `OVERPASS_URL` で指定し、なければ取りに行かない([ADR 0028](../adr/0028-do-not-query-overpass-unless-configured.md))。自宅の Overpass は立てず、PBF の取り込みに切り替える([ADR 0030](../adr/0030-import-spots-from-kansai-pbf.md))。このコードは当面残す。問い合わせと変換は、公開サーバーで 1 マスだけ確かめた |

## 6. 地図の表示

| # | 機能 | 優先度 | 状態 | 備考 |
|---|---|---|---|---|
| 6-1 | 地図の表示をすべて Google マップにする | Must | 🟨 | Android・iOS はホーム・振り返りとも google_maps_flutter で Google マップを描く。Web は flutter_map + OpenStreetMap のタイルのまま([ADR 0038](../adr/0038-show-maps-with-google-maps-on-mobile.md)、`frontend/lib/core/map/`)。画面は共通の部品 `SanpoMap` に線・円・印を渡し、どちらの地図で描くかは部品の中で決める。API キーは `frontend/android/local.properties` の `MAPS_API_KEY`(Git に入らない)。実機での見た目の確認、Web 版の Google マップ化(別のキーと料金の判断が要る)は未着手 |

---

## 現時点のスコープ外(Won't)

- 複数ユーザー間での共有・SNS 的な機能
- 経路案内(目的地までのナビゲーション)。目的を持たない散歩が対象のため
- 日本国外への対応
