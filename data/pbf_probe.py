#!/usr/bin/env python3
"""OSM の抽出データ(PBF)から散歩スポットを抜き出し、時間・メモリ・件数を測る調査スクリプト。

スポットを PBF から取り込む方針(docs/adr/0030)で、作り込む前に重さと結果を確かめるための道具。
DB には入れない。採用するタグとカテゴリは overpass_probe.py(classify / is_chain)、出力の形は
to_asset.py と同じ {"spots": [...]}。way・relation の座標は、Overpass の out center と同じく
「範囲の四角形の中心」にする。

PBF を 3 回読む(必要な点だけを覚えるため、全部の点を持つよりメモリが小さい):
    1. relation: 採用するものの、メンバーの way と node を覚える
    2. way:      採用するものと、1 で覚えたものの、点の ID を覚える
    3. node:     採用するものと、2 までで覚えた点の座標を読む
relation の中の relation はたどらない。範囲の外で切れていて点が 1 つもないものは落とす。

前提:
    pip install osmium psutil(ほかの data/ のスクリプトと違い、標準ライブラリだけでは動かない。
    仮想環境に入れる)。PBF は Geofabrik から取得する:
    https://download.geofabrik.de/asia/japan/kansai/kansai-latest.osm.pbf

使い方:
    python -I pbf_probe.py <PBF> <出力する JSON> [--compare ../frontend/assets/spots/toyonaka.json ...]
--compare に渡したスポットの ID が、抜き出した結果にもあるか、座標がどれだけ違うかを比べる。
"""

from __future__ import annotations

import argparse
import json
import math
import sys
import time
from collections import Counter
from pathlib import Path

import osmium
import psutil

sys.path.insert(0, str(Path(__file__).resolve().parent))
from overpass_probe import classify, is_chain  # noqa: E402
from to_asset import KEEP_TAGS  # noqa: E402


def wanted(o) -> dict | None:
    """採用する要素(名前があり、カテゴリに当てはまる)ならタグを返す。"""
    if "name" not in o.tags:
        return None
    tags = {t.k: t.v for t in o.tags}
    return tags if tags["name"] and classify(tags) else None


def center(points: list[tuple[float, float]]) -> tuple[float, float] | None:
    if not points:
        return None
    lats, lons = [p[0] for p in points], [p[1] for p in points]
    return (min(lats) + max(lats)) / 2, (min(lons) + max(lons)) / 2


def extract(pbf: str) -> list[dict]:
    def read(kind):
        return osmium.FileProcessor(pbf, kind)

    start = time.perf_counter()

    def lap(label: str) -> None:
        print(f"  {label}: {time.perf_counter() - start:.1f} 秒")

    rels: dict[int, tuple[dict, list[int], list[int]]] = {}
    need_ways: set[int] = set()
    need_nodes: set[int] = set()
    for r in read(osmium.osm.RELATION):
        if tags := wanted(r):
            ways = [m.ref for m in r.members if m.type == "w"]
            nodes = [m.ref for m in r.members if m.type == "n"]
            rels[r.id] = (tags, ways, nodes)
            need_ways.update(ways)
            need_nodes.update(nodes)
    lap("relation まで")

    ways: dict[int, tuple[dict | None, list[int]]] = {}
    for w in read(osmium.osm.WAY):
        tags = wanted(w)
        if tags or w.id in need_ways:
            refs = [n.ref for n in w.nodes]
            ways[w.id] = (tags, refs)
            need_nodes.update(refs)
    lap("way まで")

    pos: dict[int, tuple[float, float]] = {}
    found: list[tuple[str, dict, tuple[float, float] | None]] = []
    for n in read(osmium.osm.NODE):
        if n.id in need_nodes:
            pos[n.id] = (n.location.lat, n.location.lon)
        if tags := wanted(n):
            found.append((f"n{n.id}", tags, (n.location.lat, n.location.lon)))
    lap("node まで")

    def points(refs: list[int]) -> list[tuple[float, float]]:
        return [pos[i] for i in refs if i in pos]

    for wid, (tags, refs) in ways.items():
        if tags:
            found.append((f"w{wid}", tags, center(points(refs))))
    for rid, (tags, way_ids, node_ids) in rels.items():
        pts = points(node_ids)
        for wid in way_ids:
            if wid in ways:
                pts += points(ways[wid][1])
        found.append((f"r{rid}", tags, center(pts)))

    spots = []
    dropped = 0
    for sid, tags, p in found:
        if p is None:
            dropped += 1
            continue
        spot = {"id": sid, "name": tags["name"], "category": classify(tags),
                "lat": round(p[0], 7), "lon": round(p[1], 7)}
        if is_chain(tags):
            spot["isChain"] = True
        if extra := {k: tags[k] for k in KEEP_TAGS if k in tags}:
            spot["tags"] = extra
        spots.append(spot)
    print(f"  座標が決まらず落とした: {dropped} 件")
    return spots


def compare(spots: list[dict], path: str) -> None:
    by_id = {s["id"]: s for s in spots}
    old = json.loads(Path(path).read_text(encoding="utf-8"))["spots"]
    both = [(s, by_id[s["id"]]) for s in old if s["id"] in by_id]
    meters = sorted(
        math.hypot((a["lat"] - b["lat"]) * 111_320,
                   (a["lon"] - b["lon"]) * 111_320 * math.cos(math.radians(a["lat"])))
        for a, b in both
    )
    same_cat = sum(a["category"] == b["category"] for a, b in both)
    print(f"{Path(path).name}: {len(old)} 件中 {len(both)} 件が一致、カテゴリも同じ {same_cat} 件")
    if meters:
        print(f"  座標の差: 1m 未満 {sum(m < 1 for m in meters)} 件、最大 {meters[-1]:.1f} m")
    missing = [s["id"] for s in old if s["id"] not in by_id]
    print(f"  ない ID: {missing[:20]}")


def main() -> int:
    p = argparse.ArgumentParser()
    p.add_argument("pbf")
    p.add_argument("out")
    p.add_argument("--compare", nargs="*", default=[])
    args = p.parse_args()

    start = time.perf_counter()
    spots = extract(args.pbf)
    spots.sort(key=lambda s: s["id"])
    out = Path(args.out)
    out.write_text(json.dumps({"spots": spots}, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")

    mem = psutil.Process().memory_info()
    peak = getattr(mem, "peak_wset", None)  # Windows だけで取れる
    print(f"合計: {time.perf_counter() - start:.1f} 秒、"
          f"メモリの最大: {f'{peak / 1e6:.0f} MB' if peak else '(Windows 以外では測れない)'}")
    print(f"スポット: {len(spots)} 件、JSON: {out.stat().st_size / 1e6:.1f} MB")
    print("カテゴリ:", dict(Counter(s["category"] for s in spots).most_common()))
    print("種類:", dict(Counter(s["id"][0] for s in spots)), "/ チェーン:", sum("isChain" in s for s in spots))
    for path in args.compare:
        compare(spots, path)
    return 0


if __name__ == "__main__":
    sys.exit(main())
