#!/usr/bin/env python3
"""to_asset.py が出力したスポット JSON を、サーバーの DB に投入する SQL に変換する。

同じ ID のスポットは上書きする(何度流しても重複しない)。
SQL を標準出力に出すだけなので、Python 側に DB ドライバは要らない。

使い方(リポジトリ直下で):
    docker compose --profile seed run --rm seed   # Docker の中で実行する(compose.yaml の seed)

    # PC の Python から流す場合(docker compose up -d db で DB を起動した状態で)
    python data/import_spots.py frontend/assets/spots/*.json \\
        | docker compose exec -T db psql -U sanpo -d sanpo -v ON_ERROR_STOP=1
"""

from __future__ import annotations

import json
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


def sql_literal(text: str) -> str:
    """文字列を SQL の文字列リテラルにする(standard_conforming_strings 前提)。"""
    return "'" + text.replace("'", "''") + "'"


def main() -> int:
    if len(sys.argv) < 2:
        print(__doc__, file=sys.stderr)
        return 2

    # エリアの境界付近では同じスポットが複数ファイルに入るため、ID で重複を除く
    spots: dict[str, dict] = {}
    for path in sys.argv[1:]:
        for spot in json.loads(Path(path).read_text(encoding="utf-8"))["spots"]:
            spots[spot["id"]] = spot

    payload = json.dumps(list(spots.values()), ensure_ascii=False)
    sys.stdout.reconfigure(encoding="utf-8")
    print("BEGIN;")
    print(UPSERT.format(payload=sql_literal(payload)))
    print("COMMIT;")
    print(f"{len(spots)} 件を投入します", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
