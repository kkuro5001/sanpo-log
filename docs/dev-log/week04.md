# week04(2026-10-26〜)

## 2026-10-26

### やったこと
- CLAUDE.md を作成し、docs への記録ルールを定めた
- ADR 0007(スポットのカテゴリ定義と選別基準)を作成。spec から参照されていたが未作成だった
- ADR 0003(オフラインファースト)、0005(HTTP/3 の終端位置)、0006(OSM / Overpass の採用)を作成。README の設計判断をもとに記録した

### わかったこと・ハマったこと
- 現在のアセットを再集計した結果: 梅田 601件取得 / 名前あり460件(うちチェーン63件)、豊中 133 / 92、千里中央 82 / 43
- 「自然」「建造物」は名前ありがほぼ0件で、カテゴリとして機能していない

### 次にやること
- ADR 0001・0002・0004(README のディレクトリ構成に記載)を書く
- logic.md の「梅田 1201件中209件」と、現在のアセット(採用397件)の食い違いを確認する

## 2026-10-26(午後)

### やったこと
- スポットを端末内 DB(drift / SQLite)に保存し、周辺検索を端末内で行うようにした。画面はローカル DB だけを読む(features 3-1 のスポット部分)
- スポットを geohash 6 文字のマス目単位で取り込む仕組みを作った。未取得のマス目だけを取得し、失敗しても端末内のデータで表示を続ける([ADR 0008](../adr/0008-search-spots-on-device-by-geohash-cells.md))
- サーバーの DB を Supabase から自宅サーバーの PostgreSQL + PostGIS(Docker)に変更した([ADR 0009](../adr/0009-self-host-postgresql-instead-of-supabase.md))。`backend/compose.yaml` と `spots` テーブルを作成し、アセットの 595 件を投入した
- スポットキャッシュの鮮度・容量の対策を data-model.md に記録した(features 3-7)

### わかったこと・ハマったこと
- この PC には Visual Studio がなく、Flutter の Windows 版がビルドできない。動作確認は Chrome(Web)で行った
- drift を Web で動かすには、drift と sqlite3 パッケージのバージョンに合った `sqlite3.wasm` と `drift_worker.js` を `app/web/` に置く必要がある。パッケージを更新したら差し替えが要る
- drift の `Migrator.createTable` はテーブルに付けた `@TableIndex` を作らない。マイグレーションで `createIndex` を別に呼ぶ必要がある
- この PC には別の PostgreSQL がインストールされていて 5432 番を使っていた。sanpo+ 用は `backend/.env` で 5433 番にした
- PostGIS の `ST_GeoHash` と、アプリ側で書いた geohash の計算結果が一致することを確認した(`u4pruydqqvj`)。サーバーは生成列で geohash を持たせた
- 投入 SQL は「中身が変わらなければ `updated_at` を進めない」ようにした。2 回目の投入は `INSERT 0 0` になり、差分同期で無駄に配らずに済む
- Web 版では起動直後、日本語フォントの読み込みが終わるまでチップの文字が「□」になる

### 次にやること
- Go で `GET /cells/{geohash}/spots` を作り、アプリの取得元(`AssetSpotSource`)を API に差し替える
- スキーマ変更のためのマイグレーションツールを決める
- カテゴリの表現(端末は enum の name、サーバーは日本語ラベル)を API の型でそろえる
