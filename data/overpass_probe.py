#!/usr/bin/env python3
"""Overpass API から散歩スポット候補を取得し、カテゴリ別に集計する調査スクリプト。

本番のスポット収集バッチではなく「どんなスポットが取れるか」を確かめるための道具。
標準ライブラリのみで動く。

使い方:
    python overpass_probe.py --lat 34.7817 --lon 135.4694 --radius 1000 --name toyonaka

梅田(半径1km)での初回調査でわかったこと:
  - natural=tree が 440 件返るが名前ありは 1 件。街路樹なので除外。
  - tourism=hotel / information(board・map・guidepost)が合計 160 件。寄り道先ではないので除外。
  - historic=memorial は「国産ビール発祥の地」のような小ネタで、提案として有用。
  - amenity=cafe はチェーン店が大半のため、独立店と分けて数える。
"""

from __future__ import annotations

import argparse
import json
import sys
import urllib.error
import urllib.parse
import urllib.request
from collections import Counter
from pathlib import Path

ENDPOINT = "https://overpass-api.de/api/interpreter"

# 独自カテゴリの定義。
#   filters : Overpass に投げるタグフィルタ
#   match   : 取得後にこのカテゴリへ振り分ける判定(上から順に評価)
# 「寄り道する価値のある場所」に絞るため、サブタグの値まで列挙する方針にしている。
HISTORIC_OK = {
    "memorial",
    "monument",
    "archaeological_site",
    "wayside_shrine",
    "ruins",
    "castle",
    "tomb",
    "city_gate",
    "milestone",
    "aqueduct",
    "bridge",
}
TOURISM_OK = {
    "artwork",
    "gallery",
    "museum",
    "viewpoint",
    "attraction",
    "zoo",
    "aquarium",
    "theme_park",
    "picnic_site",
}
LEISURE_OK = {"park", "garden", "nature_reserve"}
# tree を外した。water/spring は名前ありのみ採用される運用で十分。
NATURAL_OK = {"water", "spring", "peak", "beach", "cliff", "cape", "wood", "rock"}
CULTURE_OK = {"library", "theatre", "arts_centre", "community_centre"}
PLAZA_OK = {"marketplace", "fountain"}
MANMADE_OK = {"tower", "lighthouse", "water_tower", "windmill", "watermill"}

CATEGORIES: list[tuple[str, list[str]]] = [
    ("歴史", [f'[historic~"^({"|".join(sorted(HISTORIC_OK))})$"]']),
    ("観光・文化財", [f'[tourism~"^({"|".join(sorted(TOURISM_OK))})$"]']),
    ("公園・庭園", [f'[leisure~"^({"|".join(sorted(LEISURE_OK))})$"]']),
    ("自然", [f'[natural~"^({"|".join(sorted(NATURAL_OK))})$"]']),
    ("寺社・信仰", ['[amenity=place_of_worship]']),
    ("文化施設", [f'[amenity~"^({"|".join(sorted(CULTURE_OK))})$"]']),
    ("市場・広場", [f'[amenity~"^({"|".join(sorted(PLAZA_OK))})$"]', '[place=square]']),
    ("建造物", [f'[man_made~"^({"|".join(sorted(MANMADE_OK))})$"]']),
    ("喫茶", ['[amenity=cafe]']),
]

# 知名度スコアや詳細表示に使えそうな補助タグ
INTERESTING_TAGS = [
    "wikidata",
    "wikipedia",
    "website",
    "opening_hours",
    "image",
    "description",
    "heritage",
]


def build_query(lat: float, lon: float, radius: int, timeout: int = 90) -> str:
    """全カテゴリをまとめて 1 リクエストで取得するクエリを組み立てる。"""
    parts = [
        f"  nwr(around:{radius},{lat},{lon}){f};"
        for _, filters in CATEGORIES
        for f in filters
    ]
    body = "\n".join(parts)
    return f"[out:json][timeout:{timeout}];\n(\n{body}\n);\nout center tags;"


def fetch(query: str) -> dict:
    req = urllib.request.Request(
        ENDPOINT,
        data=urllib.parse.urlencode({"data": query}).encode("utf-8"),
        headers={"User-Agent": "sanpo-plus-probe/0.1 (research)"},
    )
    with urllib.request.urlopen(req, timeout=180) as res:
        return json.loads(res.read().decode("utf-8"))


def classify(tags: dict) -> str | None:
    """要素を独自カテゴリに振り分ける。該当しなければ None。"""
    if tags.get("historic") in HISTORIC_OK:
        return "歴史"
    if tags.get("tourism") in TOURISM_OK:
        return "観光・文化財"
    if tags.get("leisure") in LEISURE_OK:
        return "公園・庭園"
    if tags.get("natural") in NATURAL_OK:
        return "自然"
    amenity = tags.get("amenity")
    if amenity == "place_of_worship":
        return "寺社・信仰"
    if amenity in CULTURE_OK:
        return "文化施設"
    if amenity in PLAZA_OK or tags.get("place") == "square":
        return "市場・広場"
    if tags.get("man_made") in MANMADE_OK:
        return "建造物"
    if amenity == "cafe":
        return "喫茶"
    return None


def is_chain(tags: dict) -> bool:
    """チェーン店かどうか。brand 系タグの有無で判定する。"""
    return any(k == "brand" or k.startswith("brand:") for k in tags)


def main() -> int:
    p = argparse.ArgumentParser()
    p.add_argument("--lat", type=float, required=True)
    p.add_argument("--lon", type=float, required=True)
    p.add_argument("--radius", type=int, default=1000, help="半径(m)")
    p.add_argument("--name", default="probe", help="出力ファイル名に使うラベル")
    p.add_argument(
        "--out-dir",
        default=str(Path(__file__).parent / "output"),
        help="生データの保存先",
    )
    args = p.parse_args()

    query = build_query(args.lat, args.lon, args.radius)
    print(f"中心: {args.lat},{args.lon}  半径: {args.radius}m", file=sys.stderr)

    try:
        data = fetch(query)
    except urllib.error.HTTPError as e:
        print(
            f"Overpass エラー {e.code}: {e.read().decode('utf-8', 'replace')[:500]}",
            file=sys.stderr,
        )
        return 1

    # 同一要素が複数フィルタで重複して返るため id で一意化
    elements = {(e["type"], e["id"]): e for e in data.get("elements", [])}

    out_dir = Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    raw_path = out_dir / f"{args.name}_r{args.radius}.json"
    raw_path.write_text(
        json.dumps({"elements": list(elements.values())}, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )

    total = Counter()  # 取得できた全件
    named = Counter()  # うち名前あり = 提案に使える
    chain = Counter()  # うちチェーン店
    tag_hits = Counter()
    examples: dict[str, list[str]] = {}

    for el in elements.values():
        tags = el.get("tags", {})
        cat = classify(tags)
        if cat is None:
            continue
        total[cat] += 1
        name = tags.get("name")
        if not name:
            continue
        named[cat] += 1
        if is_chain(tags):
            chain[cat] += 1
        else:
            examples.setdefault(cat, [])
            if len(examples[cat]) < 5:
                examples[cat].append(name)
        for t in INTERESTING_TAGS:
            if t in tags:
                tag_hits[t] += 1

    usable = sum(named.values()) - sum(chain.values())
    print()
    print(f"全件: {sum(total.values())}  名前あり: {sum(named.values())}  "
          f"チェーン除外後: {usable}")
    print()
    print(f"{'カテゴリ':<16}{'全件':>6}{'名前あり':>9}{'チェーン':>9}   例")
    print("-" * 86)
    for cat, _ in CATEGORIES:
        if total[cat] == 0:
            continue
        ex = "、".join(examples.get(cat, [])[:3])
        print(f"{cat:<16}{total[cat]:>6}{named[cat]:>9}{chain[cat]:>9}   {ex}")
    print()
    print("名前ありスポットが持つ補助タグ(知名度スコア・詳細表示の材料):")
    for t in INTERESTING_TAGS:
        if tag_hits[t]:
            print(f"  {t:<14}{tag_hits[t]:>5} 件")
    print()
    print(f"生データ: {raw_path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
