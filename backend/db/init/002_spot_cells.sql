-- サーバーが Overpass API から取得済みのマス目(docs/adr/0027)。
-- アプリに頼まれたマス目がここになければ、サーバーがその場で Overpass に取りに行き、spots に保存してからここに記録する。
-- スポットが 1 件もないマス目も記録する(何度も取りに行かないため)。
--
-- 初回起動時(DB のボリュームが空のとき)は docker-entrypoint-initdb.d が流す。
-- すでにある DB には手で流す(何度流してもよい):
--   docker compose exec -T db psql -U sanpo -d sanpo -v ON_ERROR_STOP=1 < backend/db/init/002_spot_cells.sql

CREATE TABLE IF NOT EXISTS spot_cells (
    -- geohash 6 文字のマス目。アプリの spotCellPrecision と合わせる
    cell        text PRIMARY KEY CHECK (length(cell) = 6),
    -- 取得したときに入っていたスポットの件数(調査・確認用)
    spot_count  integer NOT NULL,
    fetched_at  timestamptz NOT NULL DEFAULT now()
);
