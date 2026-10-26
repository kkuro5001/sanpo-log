-- スポットの正本。アプリはここからマス目単位で受け取り、端末内にキャッシュする。
-- 設計の考え方は docs/spec/data-model.md の「サーバー側 DB」を参照。

CREATE EXTENSION IF NOT EXISTS postgis;

CREATE TABLE spots (
    -- OSM の type 頭文字 + id(例 w240596876)。全世界で一意
    id          text PRIMARY KEY,
    name        text NOT NULL,
    -- データ収集スクリプト(data/overpass_probe.py)が付けるラベルをそのまま持つ
    category    text NOT NULL CHECK (category IN (
                    '歴史', '観光・文化財', '公園・庭園', '自然', '寺社・信仰',
                    '文化施設', '市場・広場', '建造物', '喫茶')),
    location    geography(Point, 4326) NOT NULL,
    -- アプリへの配信単位(マス目)を前方一致で引くため、座標から自動で計算して持つ
    geohash     text GENERATED ALWAYS AS (ST_GeoHash(location::geometry, 9)) STORED,
    is_chain    boolean NOT NULL DEFAULT false,
    tags        jsonb NOT NULL DEFAULT '{}',
    source      text NOT NULL DEFAULT 'osm',
    updated_at  timestamptz NOT NULL DEFAULT now()
);

-- 半径検索(ST_DWithin)用
CREATE INDEX spots_location_idx ON spots USING gist (location);
-- マス目単位の配信(left(geohash, 6) = $1)用。6 文字はアプリの spotCellPrecision と合わせる。
-- LIKE 'xn0m3k%' の前方一致用インデックスは、プレースホルダで渡すと使われないことがあるため式インデックスにした
CREATE INDEX spots_cell_idx ON spots (left(geohash, 6));
-- 差分同期(updated_at > 前回の同期時刻)用
CREATE INDEX spots_updated_at_idx ON spots (updated_at);
