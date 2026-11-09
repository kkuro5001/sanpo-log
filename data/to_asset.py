#!/usr/bin/env python3
"""overpass_probe.py の生データを、アプリのアセット用 JSON に変換する。

Overpass の生データは 1 要素あたり数十個のタグを持ち、提案表示には不要な情報が多い。
アプリが必要とする項目だけに絞り、採用基準(名前あり)を満たすものだけを出力する。

使い方:
    python to_asset.py output/toyonaka_r1000.json ../frontend/assets/spots/toyonaka.json
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
from overpass_probe import classify, is_chain  # noqa: E402

# アプリ側で保持するタグ(詳細シートの表示に使う)
KEEP_TAGS = ["wikipedia", "wikidata", "website", "opening_hours", "description"]


def coords(el: dict) -> tuple[float, float] | None:
    """node は lat/lon、way/relation は out center が付けた center を使う。"""
    if "lat" in el and "lon" in el:
        return el["lat"], el["lon"]
    if "center" in el:
        return el["center"]["lat"], el["center"]["lon"]
    return None


def main() -> int:
    if len(sys.argv) != 3:
        print(__doc__)
        return 2
    src, dst = Path(sys.argv[1]), Path(sys.argv[2])

    els = json.loads(src.read_text(encoding="utf-8"))["elements"]
    spots = []
    for el in els:
        tags = el.get("tags", {})
        name = tags.get("name")
        category = classify(tags)
        if not name or category is None:
            continue
        pos = coords(el)
        if pos is None:
            continue
        spot = {
            # OSM の type+id は全世界で一意なので、そのまま安定した ID として使える
            "id": f"{el['type'][0]}{el['id']}",
            "name": name,
            "category": category,
            "lat": round(pos[0], 7),
            "lon": round(pos[1], 7),
        }
        if is_chain(tags):
            spot["isChain"] = True
        extra = {k: tags[k] for k in KEEP_TAGS if k in tags}
        if extra:
            spot["tags"] = extra
        spots.append(spot)

    # 表示順の安定のため、名前で固定ソートしておく
    spots.sort(key=lambda s: (s["category"], s["name"]))

    dst.parent.mkdir(parents=True, exist_ok=True)
    dst.write_text(
        json.dumps({"spots": spots}, ensure_ascii=False, indent=2), encoding="utf-8"
    )
    print(f"{len(spots)} 件を書き出しました -> {dst}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
