# 0035. Go の API は、読むだけの専用のロールで Supabase につなぐ

- 状態: 採用(2026-12-07 にロールを作った。API はまだこのロールでつないでいない)
- 日付: 2026-12-07

## 背景

[ADR 0034](0034-run-supabase-in-dedicated-lxc-with-minimal-services.md) で、スポットの表を Supabase の `public` に置き、RLS をかけてポリシーを作らずに閉じた。表の持ち主の `postgres` は RLS を受けないので、API は `postgres` でつなげば今のまま動く。

しかし `postgres` は、表を作る・消すことも、Supabase Auth の利用者の情報を読むこともできる。API に不具合や攻撃があったときの被害が大きい。

API が DB に書き込むのは、Overpass からマス目を取りに行ったときだけ(`backend/internal/repository/spot.go`)。Overpass は使わない方針で([ADR 0030](0030-import-spots-from-kansai-pbf.md))、スポットは PBF から手で入れる。

## 決定

**API 専用のロール `sanpo_api` を作り、スポットの表を読むことだけを許す。**

- `GRANT SELECT ON spots, spot_cells`。書き込み・削除・表の作成の権限は与えない
- RLS は外さず、`sanpo_api` にだけ読んでよいポリシー(`sanpo_api_read`、`USING (true)`)を足す。anon キーからは今までどおり見えない
- PostGIS は `extensions` にあるので、ロールの `search_path` を `public, extensions` にし、`extensions` の `USAGE` を与える
- パスワードはサーバー(コンテナ 107)の中で `openssl rand -hex 24` で作り、`/root/sanpo-api-db.pass`(root だけが読める)に置く。画面にもチャットにも出さない
- 接続は Supavisor のセッションモード(ポート 5432)を通す。ユーザー名は `sanpo_api.<POOLER_TENANT_ID>`、DB 名は `postgres`

スポットを入れ直すときは、今までどおり `postgres` で行う。

## 検討した選択肢

| 選択肢 | 良い点 | 悪い点 |
|---|---|---|
| **読むだけのロール(採用)** | 被害を最小にできる | Overpass から取る作りに戻すなら、権限を足す必要がある |
| `postgres` のまま | 何もしなくてよい | 権限が強すぎる |
| 読み書きできるロール | Overpass から取る作りもそのまま動く | 使わない書き込みの権限を持たせることになる |
| ロールに `BYPASSRLS` を付ける | ポリシーが要らない | RLS をかける表が増えたとき、意図せず全部読めてしまう |

## 結果

### 良くなること

- Supavisor を通して `sanpo_api` でつなぎ、スポットを 62,561 件読めること、PostGIS の関数(`ST_DWithin`)が使えること、削除が `permission denied for table spots` で断られることを確かめた

### 課題として残ること

- API の設定(`DATABASE_URL`)はまだ変えていない。配置のブランチを直すときに、このロールでつなぐ
- `OVERPASS_URL` を設定すると、API は書き込もうとして失敗する。使うなら権限を足す
- パスワードを変える手順は決めていない
