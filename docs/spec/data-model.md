# データモデル

最終更新: 2026-12-14

現時点で**確定しているのはアプリ内のスポットモデルだけ**。サーバー側の DB は未設計で、以下は検討メモを含む。

---

## 1. スポット(確定・実装済み)

調査で実際に取得できたデータをもとに決めた。アプリ内の表現は `frontend/lib/features/spots/spot.dart`。

| 項目 | 型 | 必須 | 内容 |
|---|---|---|---|
| `id` | string | ✓ | OSM の type 頭文字 + id(例 `w240596876`) |
| `name` | string | ✓ | 名称。**名前のないものはスポットとして扱わない** |
| `category` | enum | ✓ | 独自カテゴリ(後述) |
| `lat` / `lon` | float | ✓ | 代表座標 |
| `isChain` | bool | | チェーン店か。OSM の `brand` タグ由来 |
| `tags` | map | | `wikipedia` `wikidata` `website` `opening_hours` `description` |

### ID について

OSM の type + id をそのまま使う。全世界で一意であり、独自採番が不要。差分同期の突き合わせキーにもなる。

### カテゴリ

| カテゴリ | 対応する OSM タグ |
|---|---|
| 歴史 | `historic=memorial\|monument\|archaeological_site\|tomb\|wayside_shrine\|ruins\|castle\|city_gate\|milestone\|aqueduct\|bridge` |
| 観光・文化財 | `tourism=artwork\|gallery\|museum\|viewpoint\|attraction\|zoo\|aquarium\|theme_park\|picnic_site` |
| 公園・庭園 | `leisure=park\|garden\|nature_reserve` |
| 自然 | `natural=water\|spring\|peak\|beach\|cliff\|cape\|wood\|rock` |
| 寺社・信仰 | `amenity=place_of_worship` |
| 文化施設 | `amenity=library\|theatre\|arts_centre\|community_centre` |
| 市場・広場 | `amenity=marketplace\|fountain`, `place=square` |
| 建造物 | `man_made=tower\|lighthouse\|water_tower\|windmill\|watermill` |
| 喫茶 | `amenity=cafe` |

決定の経緯と除外したタグは [ADR 0007](../adr/0007-spot-category-definition.md)。

### 既知の問題

- カテゴリ定義が `data/overpass_probe.py`(Python)と `spot.dart`(Dart)に**二重に存在する**。現在は手で同期している。API 化のタイミングで OpenAPI からの生成に寄せる
- `isChain` は OSM の `brand` タグ依存のため郊外では機能しない(梅田63件検出 / 豊中0件)

---

## 2. サーバー側 DB(一部実装済み)

PostgreSQL 17 + PostGIS 3.5。自宅サーバーの Docker で動かす([ADR 0009](../adr/0009-self-host-postgresql-instead-of-supabase.md))。**セルフホストした Supabase の PostgreSQL に移す予定**([ADR 0011](../adr/0011-self-host-supabase.md))。Supabase は 2026-12-07 に立て、同じ表と関西のスポットを入れた。表には RLS をかけ、Supabase の REST API からは読み書きできない([ADR 0034](../adr/0034-run-supabase-in-dedicated-lxc-with-minimal-services.md))。自宅サーバーの API は `deploy/compose.yaml` で動かし、Supabase に `sanpo_api` でつなぐ([ADR 0031](../adr/0031-deploy-to-home-server-from-cd.md))。スキーマの変更は手で流す(移行の仕組みはまだない)。軌跡・滞在の表もサーバーに置き、利用者本人の行だけを読み書きできるようにする([ADR 0012](../adr/0012-store-tracks-on-device-and-sync-to-supabase.md))。ローカル開発ではリポジトリ直下の `compose.yaml` で API・Web 版と一緒に起動し([ADR 0016](../adr/0016-run-dev-stack-with-docker-compose.md))、スキーマは `backend/db/init/001_schema.sql`・`002_spot_cells.sql`。

### spots(実装済み)

スポットの正本。入り方は次のとおり。実装済みのものは、同じ ID は上書きし、中身が変わらなければ `updated_at` を進めない。

- 調査用アセットの 3 か所:`data/import_spots.py` で投入する
- 関西の全体:PBF から `data/pbf_probe.py` で抜き出し、`data/import_spots.py --region` で投入する([ADR 0030](../adr/0030-import-spots-from-kansai-pbf.md)・[ADR 0032](../adr/0032-mark-region-cells-and-delete-missing-spots.md)。PC の DB で確かめた。アプリでの表示と自宅サーバーは未確認)
- `OVERPASS_URL` を設定したとき:アプリに頼まれたときに API が Overpass から取得して入れる([ADR 0027](../adr/0027-fetch-spot-cells-on-demand-from-self-hosted-overpass.md))

API `GET /cells/{geohash}/spots`(`backend/internal/handler/spot.go`)がマス目単位でアプリに配る。マス目は 6 文字に固定し、それ以外は 400 を返す(短い geohash で広い範囲を一度に読ませないため)。レスポンスはアセットの JSON と同じ形 `{"spots": [{id, name, category, lat, lon, isChain?, tags?}]}`。

| 列 | 型 | 内容 |
|---|---|---|
| `id` | text 主キー | OSM の type + id |
| `name` | text | 名称 |
| `category` | text | データ収集スクリプトが付ける日本語ラベル。CHECK 制約で 9 種に限定 |
| `location` | geography(Point, 4326) | 座標 |
| `geohash` | text(生成列) | `location` から自動計算(9 文字)。アプリ側の計算結果と一致することを確認済み |
| `is_chain` | boolean | チェーン店か |
| `tags` | jsonb | 補助タグ |
| `source` | text | 取得元(現在は `osm` のみ) |
| `updated_at` | timestamptz | 最終更新。差分同期に使う |

インデックス: `location`(GiST、半径検索)、`left(geohash, 6)`(マス目単位の配信)、`updated_at`(差分同期)

### spot_cells(サーバー側、実装済み)

API が Overpass から取得済みのマス目(`backend/db/init/002_spot_cells.sql`)。端末側の同名の表とは別物。

| 列 | 型 | 内容 |
|---|---|---|
| `cell` | text 主キー | geohash 6 文字のマス目 |
| `spot_count` | integer | 取得したときのスポットの件数(調査・確認用) |
| `fetched_at` | timestamptz | 取得日時 |

- ここにないマス目を頼まれたら、API(`service.SpotService`)が Overpass(`OVERPASS_URL`)に取りに行く
  - `OVERPASS_URL` がなければ取りに行かず、`spots` にある分だけを返す。1 件もなければ 503([ADR 0028](../adr/0028-do-not-query-overpass-unless-configured.md))
  - マス目の範囲で問い合わせ、そのマス目のスポットを `spots` に入れ替えてから記録する(`SpotRepository.ReplaceCell`)
  - 取得結果にないスポットは、そのマス目から消す
- スポットが 0 件のマス目も記録する。取得に失敗したマス目は記録しない(503 を返し、アプリがあとで取り直す)
- PBF の取り込み(`--region`)は、境界の内側のマス目を 0 件のものも含めて記録し、今回の結果にないスポットを消す([ADR 0032](../adr/0032-mark-region-cells-and-delete-missing-spots.md))
- `seed`(`--region` なし)で投入したスポットのマス目は、ここに記録しない。初めて頼まれたときに Overpass から取り直す
- 自宅の Overpass には関西しかないため、関西の外は 0 件で記録される。地域を広げたら `DELETE FROM spot_cells WHERE spot_count = 0` で取り直させる
- 取得済みのマス目は、今は取り直さない(鮮度は下の「スポットキャッシュの鮮度と容量」と同じ課題)

未実装・未決:

- `popularity_score`(知名度スコア。下記の通り方式未決)
- 複数ソース(OSM / Foursquare / Wikipedia / 自治体)を統合するため、**重複排除の方式が未決**。座標の近さと名称の類似で寄せる想定だが未検証
- カテゴリの表現が端末側(enum の name)とサーバー側(日本語ラベル)で異なる。API の型を OpenAPI で定める際にどちらかに寄せる
- スキーマ変更の仕組み。現在は初回起動時の初期化 SQL のみで、2 回目以降の変更にはマイグレーションツールが要る

### 知名度スコア

**未解決。** Wikipedia 閲覧数を使う前提だったが、調査の結果 `wikipedia` タグが付くのは梅田で7%、千里中央で5%に過ぎず、大半のスポットにスコアが付かない。カテゴリごとの基準値や、OSM タグの豊富さを併用する案を検討中。

---

## 3. 端末側 DB(一部実装済み)

drift / SQLite を前提とする([ADR 0003](../adr/0003-offline-first.md))。スポットはマス目単位で取得し、周辺検索は端末内で行う([ADR 0008](../adr/0008-search-spots-on-device-by-geohash-cells.md))。定義は `frontend/lib/core/database/app_database.dart`。現在のスキーマバージョンは 5。外部キー制約は接続ごとに `PRAGMA foreign_keys = ON` で有効にしている。表の型の `DATETIME` は drift の `DateTimeColumn` のことで、SQLite には INTEGER の UNIX 秒(ミリ秒ではない)で入る。bool は INTEGER の 0/1、enum は名前の文字列で入る(Android 実機の DB で確かめた。[experiments/android-track-data.md](../experiments/android-track-data.md))。Android では画面と記録用の裏の処理が別々に接続して同時に書き込むため、WAL モード(`journal_mode = WAL`)にし、書き込みが重なったときは最大 5 秒待つ(`busy_timeout = 5000`)([ADR 0018](../adr/0018-keep-recording-after-app-closed-on-android.md))。

| テーブル | 役割 | 状態 |
|---|---|---|
| `spots` | サーバーから取得したスポットのキャッシュ | ✅ |
| `spot_cells` | 取得済みの geohash マス目と取得日時 | ✅ |
| `tracks` / `track_points` | 軌跡。入手元(`googleTimeline` / `appGps`)を持つ。点は測位したままを保存し、ノイズ除去は読むときに行う([ADR 0015](../adr/0015-save-raw-gps-points-on-manual-start.md)) | ✅(アプリの GPS 記録のみ) |
| `visited_spots` | 利用者が「行った」にしたスポット(features 1-12) | ✅ |
| `visits` | 滞在した区間。Google タイムラインの滞在と、アプリで検出した滞在を同じ表に入れる | ⬜ |
| `outbox` | 送信待ちキュー。冪等キーを持つ | ⬜ |

### spots(実装済み)

| 列 | 型 | 内容 |
|---|---|---|
| `id` | TEXT 主キー | OSM の type + id |
| `name` | TEXT | 名称 |
| `category` | TEXT | enum の name(`park` など)。日本語ラベルは表示の都合で変わりうるため使わない |
| `lat` / `lon` | REAL | 座標 |
| `geohash` | TEXT | 座標の geohash(9 文字)。前方一致でマス目単位の入れ替えに使う |
| `is_chain` | INTEGER | チェーン店か |
| `tags` | TEXT | 補助タグの JSON。検索条件に使わないため 1 列にまとめた |

インデックス: `(lat, lon)`(周辺検索の四角形絞り込み)、`geohash`(マス目単位の削除)

**正本はサーバー側にあり、このテーブルは消えても取り直せるキャッシュ。** スキーマ変更時のマイグレーションでは作り直して取り直させる。

### spot_cells(実装済み)

| 列 | 型 | 内容 |
|---|---|---|
| `geohash` | TEXT 主キー | マス目(6 文字、約 1km 四方) |
| `fetched_at` | DATETIME | 取得日時 |

ここにあるマス目はサーバーに問い合わせない。取得に失敗したマス目は記録しないため、次の機会に取り直される。

### tracks(実装済み)

散歩 1 回分の記録。モデルは `frontend/lib/features/tracks/track.dart`、読み書きは `frontend/lib/features/tracks/track_repository.dart`。**端末にしかない記録なので、スキーマを変えるときも作り直さず中身を残す。**

| 列 | 型 | 内容 |
|---|---|---|
| `id` | TEXT 主キー | 端末で作る 128 ビットの乱数(16 進数 32 文字)。サーバーへ同期するときの冪等キーにする |
| `source` | TEXT | 入手元。enum の name(`appGps` / `googleTimeline`) |
| `started_at` | DATETIME | 記録を始めた日時 |
| `ended_at` | DATETIME NULL | 記録を終えた日時。記録中は NULL。一度付けたら書き換えない(画面と裏の処理の両方が終えようとしても、最初の日時を残す)。終えられなかったもの(裏の処理ごと止まったなど)は、次に記録を始めるときに最後の点の時刻(点がなければ開始日時)で埋める |

### track_points(実装済み)

軌跡の点。測位したままの値で、保存後に書き換えない。

| 列 | 型 | 内容 |
|---|---|---|
| `id` | INTEGER 主キー | 自動採番 |
| `track_id` | TEXT | `tracks.id`。軌跡を消すと点も消える(`ON DELETE CASCADE`)。履歴の削除(`deleteTrack`)は終了日時のある軌跡だけを消す([ADR 0022](../adr/0022-delete-finished-walks-from-history.md)) |
| `recorded_at` | DATETIME | 端末が測位した日時 |
| `lat` / `lon` | REAL | 座標 |
| `accuracy` | REAL | 水平方向の精度(m) |
| `altitude` | REAL NULL | 高度(m)。端末が精度を返さないときは NULL |
| `speed` | REAL NULL | 速度(m/s)。端末が精度を返さないときは NULL |

インデックス: `(track_id, recorded_at)`(軌跡ごとに時刻順で読む)、`recorded_at`(振り返りで、日付と時間の範囲から軌跡をまたいで点を探す。v4 で追加、[ADR 0017](../adr/0017-select-history-by-day-and-time-range.md))

### visited_spots(実装済み)

利用者がスポットの詳細の「行った」ボタンで付けたスポット。読み書きは `frontend/lib/features/spots/visited_spot_repository.dart`。v5 で追加。**端末にしかない記録なので、スキーマを変えるときも作り直さず中身を残す。** `spots` はマス目ごとに消して入れ替えるキャッシュなので、そこに列を足さず別の表にし、外部キーも張らない([ADR 0040](../adr/0040-keep-visited-spots-in-separate-table.md))。スポットがキャッシュから消えても記録は残り、同じ ID で取り直されればまた「行った」として出る。

| 列 | 型 | 内容 |
|---|---|---|
| `spot_id` | TEXT 主キー | `spots.id` と同じ値(OSM の type + id) |
| `visited_at` | DATETIME | 初めて「行った」にした日時。もう一度付けても書き換えない。取り消すと行ごと消す |

### スポットキャッシュの鮮度と容量(未対応)

現状、**一度取り込んだマス目は更新も削除もされない。** 歩いた範囲が広がるほど増え続ける。

見積もり(未計測):スポット 1 件は数百バイト、1 マスは都心で数百件・住宅地で数十件のため、1 マス最大 100KB 前後。毎日 10 マス分の新しい場所を歩いても 1 日 1MB 未満。検索はインデックスで周辺だけを読むため、件数が増えても速度はほぼ変わらない。

先に問題になるのは容量より**鮮度**(閉店などに気づけない)と考えている。

| 対策 | 内容 | 優先 | 時期 |
|---|---|---|---|
| 古いマス目の再取得 | `fetched_at` が一定期間より古いマス目を、電波のあるときに取り直す | 高 | 差分同期(features 3-3)と同時 |
| 使っていないマス目の削除 | 「最後に表示した日時」を記録し、長期間使っていないマス目や、合計が上限を超えた分を古い順に消す | 低 | 実際の容量を計測してから判断 |

未決の点:

- 再取得までの期間(スポットの変化の頻度を見て決める)
- 容量の上限値、削除の基準期間
- 容量の計測方法(実機で数週間使った DB サイズを記録する)

注意:同じ DB に今後は軌跡も保存する。軌跡は端末にしかない記録なので、**容量対策で DB ごと消すことはしない。** 削除の対象は `spots` / `spot_cells` に限る。

### アウトボックス

送信データごとに一意な ID を持たせ、サーバー側で重複を弾く。失敗時は指数バックオフ + ジッターで再送。

---

## 4. 今は存在しないもの

- ユーザーテーブル(匿名利用のため)
- 認証トークンの永続化
