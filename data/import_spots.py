#!/usr/bin/env python3
"""to_asset.py が出力したスポット JSON を、サーバーの DB に投入する SQL に変換する。

同じ ID のスポットは上書きする(何度流しても重複しない)。
SQL を標準出力に出すだけなので、Python 側に DB ドライバは要らない。

使い方(リポジトリ直下で):
    docker compose --profile seed run --rm seed   # Docker の中で実行する(compose.yaml の seed)

    # PC の Python から流す場合(docker compose up -d db で DB を起動した状態で)
    python data/import_spots.py frontend/assets/spots/*.json \\
        | docker compose exec -T db psql -U sanpo -d sanpo -v ON_ERROR_STOP=1

    # 関西の PBF から抜き出した結果(pbf_probe.py の出力)を、地域の全体として投入する(docs/adr/0032)
    python data/import_spots.py --region kansai.poly kansai_spots.json | (上と同じ psql)

--region には、その PBF と同じ範囲の境界ファイル(Geofabrik の <地域>.poly)を渡す。渡すと、スポットの上書きに加えて
次を行う(1 つのトランザクション)。境界にかかるマス目は、データが一部しかないので対象にしない。
    - 境界の内側のマス目を、0 件のものも含めて spot_cells に取得済みとして記録する
    - 境界の内側で、今回の JSON にないスポット(OSM で消えたもの)を DB から消す
壊れた JSON でスポットを大量に消さないよう、件数が --min-spots(既定 30000)より少なければ止まる。
"""

from __future__ import annotations

import argparse
import json
import math
import sys
from pathlib import Path

UPSERT = """\
INSERT INTO spots (id, name, category, location, is_chain, tags)
SELECT
    s.id,
    s.name,
    s.category,
    ST_SetSRID(ST_MakePoint(s.lon, s.lat), 4326)::geography,
    COALESCE(s."isChain", false),
    COALESCE(s.tags, '{{}}'::jsonb)
FROM jsonb_to_recordset({payload}::jsonb) AS s(
    id text, name text, category text, lat float8, lon float8,
    "isChain" boolean, tags jsonb
)
ON CONFLICT (id) DO UPDATE SET
    name       = EXCLUDED.name,
    category   = EXCLUDED.category,
    location   = EXCLUDED.location,
    is_chain   = EXCLUDED.is_chain,
    tags       = EXCLUDED.tags,
    updated_at = now()
-- 中身が変わっていないスポットは updated_at を進めない(差分同期で無駄に配らないため)
WHERE (spots.name, spots.category, spots.location, spots.is_chain, spots.tags)
    IS DISTINCT FROM
      (EXCLUDED.name, EXCLUDED.category, EXCLUDED.location, EXCLUDED.is_chain, EXCLUDED.tags);
"""


# 境界の内側のマス目を記録し、今回の結果にないスポットを消す。cells は {マス目: 件数}、ids は今回のスポットの ID
REGION = """\
CREATE TEMP TABLE region_cells ON COMMIT DROP AS
SELECT key AS cell, value::integer AS spot_count FROM jsonb_each_text({cells}::jsonb);
CREATE TEMP TABLE region_ids ON COMMIT DROP AS
SELECT value AS id FROM jsonb_array_elements_text({ids}::jsonb);
ANALYZE region_cells;
ANALYZE region_ids;
DELETE FROM spots
WHERE source = 'osm'
  AND left(geohash, 6) IN (SELECT cell FROM region_cells)
  AND NOT EXISTS (SELECT 1 FROM region_ids r WHERE r.id = spots.id);
INSERT INTO spot_cells (cell, spot_count)
SELECT cell, spot_count FROM region_cells
ON CONFLICT (cell) DO UPDATE SET spot_count = EXCLUDED.spot_count, fetched_at = now();
"""

# geohash 6 文字のマス目は、経度・緯度をそれぞれ 2^15 に分けたもの(アプリの spotCellPrecision と同じ)
GRID = 1 << 15
BASE32 = "0123456789bcdefghjkmnpqrstuvwxyz"


def grid(lat: float, lon: float) -> tuple[int, int]:
    """座標の入るマス目の番号(経度方向、緯度方向)。"""
    return math.floor((lon + 180) / 360 * GRID), math.floor((lat + 90) / 180 * GRID)


def cell_name(ix: int, iy: int) -> str:
    """マス目の番号を geohash 6 文字にする。"""
    bits = 0
    for i in range(14, -1, -1):
        bits = (bits << 2) | ((ix >> i & 1) << 1) | (iy >> i & 1)
    return "".join(BASE32[bits >> s & 31] for s in range(25, -1, -5))


def read_poly(path: str) -> list[list[tuple[float, float]]]:
    """.poly を読み、輪(経度・緯度の並び)のリストを返す。穴(! の輪)も同じように扱える(偶奇で数えるため)。"""
    rings: list[list[tuple[float, float]]] = []
    ring: list[tuple[float, float]] | None = None
    for line in Path(path).read_text(encoding="utf-8").splitlines()[1:]:
        words = line.split()
        if not words:
            continue
        if words[0] == "END":
            if ring is not None:
                rings.append(ring)
            ring = None
        elif ring is None:
            ring = []
        else:
            ring.append((float(words[0]), float(words[1])))
    return rings


def cells_inside(rings: list[list[tuple[float, float]]]) -> set[str]:
    """境界の内側に完全に入るマス目。境界の線が通るマス目と、その隣は除く。"""
    edges = [(a, b) for ring in rings for a, b in zip(ring, ring[1:] + ring[:1]) if a != b]
    border: set[tuple[int, int]] = set()
    for (x1, y1), (x2, y2) in edges:
        steps = max(1, math.ceil(max(abs(x2 - x1), abs(y2 - y1)) / 0.002))
        for i in range(steps + 1):
            ix, iy = grid(y1 + (y2 - y1) * i / steps, x1 + (x2 - x1) * i / steps)
            border.update((ix + dx, iy + dy) for dx in (-1, 0, 1) for dy in (-1, 0, 1))

    inside: set[str] = set()
    for iy in range(min(y for _, y in border), max(y for _, y in border) + 1):
        lat = (iy + 0.5) / GRID * 180 - 90
        xs = sorted(x1 + (lat - y1) / (y2 - y1) * (x2 - x1)
                    for (x1, y1), (x2, y2) in edges if (y1 > lat) != (y2 > lat))
        for left, right in zip(xs[::2], xs[1::2]):
            for ix in range(grid(lat, left)[0], grid(lat, right)[0] + 1):
                if (ix, iy) not in border:
                    inside.add(cell_name(ix, iy))
    return inside


def sql_literal(text: str) -> str:
    """文字列を SQL の文字列リテラルにする(standard_conforming_strings 前提)。"""
    return "'" + text.replace("'", "''") + "'"


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("files", nargs="+")
    p.add_argument("--region", help="地域の境界(.poly)。JSON がその地域の全体であるときだけ渡す")
    p.add_argument("--min-spots", type=int, default=30000, help="--region のとき、これより少なければ止まる")
    args = p.parse_args()

    # エリアの境界付近では同じスポットが複数ファイルに入るため、ID で重複を除く
    spots: dict[str, dict] = {}
    for path in args.files:
        for spot in json.loads(Path(path).read_text(encoding="utf-8"))["spots"]:
            spots[spot["id"]] = spot

    region = ""
    if args.region:
        if len(spots) < args.min_spots:
            print(f"{len(spots)} 件しかないので止めます(--min-spots {args.min_spots})", file=sys.stderr)
            return 1
        cells = dict.fromkeys(sorted(cells_inside(read_poly(args.region))), 0)
        if not cells:
            print("境界の内側のマス目がないので止めます", file=sys.stderr)
            return 1
        for spot in spots.values():
            cell = cell_name(*grid(spot["lat"], spot["lon"]))
            if cell in cells:
                cells[cell] += 1
        region = REGION.format(cells=sql_literal(json.dumps(cells)), ids=sql_literal(json.dumps(list(spots))))
        print(f"境界の内側のマス目 {len(cells)}(うち 0 件 {sum(n == 0 for n in cells.values())})、"
              f"その中のスポット {sum(cells.values())} 件", file=sys.stderr)

    payload = json.dumps(list(spots.values()), ensure_ascii=False)
    sys.stdout.reconfigure(encoding="utf-8", newline="\n")
    print("BEGIN;")
    print(UPSERT.format(payload=sql_literal(payload)))
    if region:
        print(region)
    print("COMMIT;")
    print(f"{len(spots)} 件を投入します", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
