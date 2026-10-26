# データモデル

最終更新: 2026-10-19

現時点で**確定しているのはアプリ内のスポットモデルだけ**。サーバー側の DB は未設計で、以下は検討メモを含む。

---

## 1. スポット(確定・実装済み)

調査で実際に取得できたデータをもとに決めた。アプリ内の表現は `app/lib/features/spots/spot.dart`。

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

## 2. サーバー側 DB(未設計・検討メモ)

PostgreSQL + PostGIS を前提とする。

### spots

スポットのマスタ。バッチで投入する。

想定カラム: `id`(ソース種別 + ソース内 ID)、`name`、`category`、`location`(geography(Point,4326))、`popularity_score`、`source`、`tags`(jsonb)、`updated_at`

- 周辺検索は `ST_DWithin` + GiST インデックス
- 差分同期のため `updated_at` にインデックスが要る
- 複数ソース(OSM / Foursquare / Wikipedia / 自治体)を統合するため、**重複排除の方式が未決**。座標の近さと名称の類似で寄せる想定だが未検証

### 知名度スコア

**未解決。** Wikipedia 閲覧数を使う前提だったが、調査の結果 `wikipedia` タグが付くのは梅田で7%、千里中央で5%に過ぎず、大半のスポットにスコアが付かない。カテゴリごとの基準値や、OSM タグの豊富さを併用する案を検討中。

---

## 3. 端末側 DB(未設計・検討メモ)

drift / SQLite を前提とする([ADR 0003](../adr/0003-offline-first.md))。

| テーブル | 役割 |
|---|---|
| `spots` | サーバーから取得したスポットのキャッシュ。差分同期で更新 |
| `tracks` / `track_points` | 軌跡。生の測位点と、ノイズ除去後の点を分けて持つか要検討 |
| `visits` | 滞在として検出した区間 |
| `outbox` | 送信待ちキュー。冪等キーを持つ |
| `sync_state` | 最後に同期した時刻、geohash マス目ごとの取得状況 |

### アウトボックス

送信データごとに一意な ID を持たせ、サーバー側で重複を弾く。失敗時は指数バックオフ + ジッターで再送。

---

## 4. 今は存在しないもの

- ユーザーテーブル(匿名利用のため)
- 認証トークンの永続化
