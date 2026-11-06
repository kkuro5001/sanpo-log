#!/usr/bin/env python3
"""Google マップのタイムラインを書き出した JSON の形式(構造)を調べる。

タイムラインの書き出し形式は公式に説明されておらず、これまでにも変わってきた
(`Records.json` → 月ごとの Semantic Location History → 端末から書き出す `semanticSegments`)。
取り込み処理(features.md 2-7)を作る前に、手元のファイルがどの形式で、
どんなキーをどんな型で持っているかを確かめるために使う。

出力するもの:
    - 推定した形式と、要素の件数
    - 記録の期間(ISO 8601 の日時文字列から最も古い日・新しい日)と年ごとの件数
    - キーの木構造。キーごとの出現回数・型・文字列の「形」

個人情報を出さないため、既定では値そのものは出さない。文字列は数字を 9、英字を x、
漢字・かななどを * に置き換えた「形」だけを出す
(例 `geo:34.70,135.49` → `xxx:99.99,999.99`、`梅田駅` → `***`)。
`--values` を付けると、`WALKING` や `HOME` のような大文字と `_` だけの文字列
(移動手段や滞在の種類などの定数)に限って、値の種類が少ないものを実際の値で出す。
念のため、出力を docs に貼るときは中身を確認すること。

前提:
    - 標準ライブラリだけで動く(Python 3.10 以上)
    - 書き出したファイルは data/private/ に置く(.gitignore で除外している)

使い方:
    python inspect_timeline.py private/Timeline.json
    python inspect_timeline.py private/Timeline.json --values
    python inspect_timeline.py private/Timeline.json > private/timeline_structure.txt
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from collections import Counter
from dataclasses import dataclass, field
from pathlib import Path

# 文字列の「形」をキーごとに何種類まで覚えるか
MAX_SHAPES = 3
# --values で実際の値を出すのは、値の種類がこの数以下のキーだけ
MAX_ENUM_VALUES = 20
# --values で実際の値を出す文字列の最大長
MAX_ENUM_LENGTH = 40
# --values で実際の値を出してよい文字列(大文字と _ だけの定数)。場所の ID などは除く
ENUM_VALUE = re.compile(r"^[A-Z][A-Z_]*$")

ISO_DATETIME = re.compile(r"^\d{4}-\d{2}-\d{2}T")
DIGIT = re.compile(r"\d")
ASCII_LETTER = re.compile(r"[A-Za-z]")
# 数字・英字・_ を除いた文字(漢字・かななど)。° や記号は含まない
OTHER_LETTER = re.compile(r"[^\W\d_A-Za-z]")


@dataclass
class PathStat:
    """木構造の 1 つのキー(パス)についての集計。"""

    count: int = 0
    types: Counter = field(default_factory=Counter)
    shapes: Counter = field(default_factory=Counter)
    values: Counter = field(default_factory=Counter)
    # 定数の形でない・長すぎるなどで、実際の値を出さない文字列があったか
    has_unsafe_value: bool = False


def type_name(value: object) -> str:
    if value is None:
        return "null"
    if isinstance(value, bool):
        return "bool"
    if isinstance(value, int):
        return "int"
    if isinstance(value, float):
        return "float"
    if isinstance(value, str):
        return "str"
    if isinstance(value, list):
        return "list"
    return "object"


def shape_of(text: str) -> str:
    """数字を 9、英字を x、漢字・かななどを * に置き換え、長すぎる文字列は切り詰める。"""
    shape = OTHER_LETTER.sub("*", ASCII_LETTER.sub("x", DIGIT.sub("9", text)))
    return shape if len(shape) <= 60 else shape[:57] + "..."


class Inspector:
    """JSON 全体をたどり、キーごとの集計と期間を求める。"""

    def __init__(self) -> None:
        self.stats: dict[str, PathStat] = {}
        self.first_date: str | None = None
        self.last_date: str | None = None
        self.dates_by_year: Counter = Counter()

    def walk(self, value: object, path: str) -> None:
        stat = self.stats.setdefault(path, PathStat())
        stat.count += 1
        stat.types[type_name(value)] += 1

        if isinstance(value, dict):
            for key, child in value.items():
                self.walk(child, f"{path}.{key}" if path else key)
        elif isinstance(value, list):
            # 配列の中身はまとめて 1 つのパス(`[]`)として数える
            for child in value:
                self.walk(child, f"{path}[]")
        elif isinstance(value, str):
            self._record_string(stat, value)

    def _record_string(self, stat: PathStat, text: str) -> None:
        shape = shape_of(text)
        if shape in stat.shapes or len(stat.shapes) < MAX_SHAPES:
            stat.shapes[shape] += 1

        if not ENUM_VALUE.match(text) or len(text) > MAX_ENUM_LENGTH:
            stat.has_unsafe_value = True
        elif text in stat.values or len(stat.values) <= MAX_ENUM_VALUES:
            stat.values[text] += 1

        if ISO_DATETIME.match(text):
            day = text[:10]
            if self.first_date is None or day < self.first_date:
                self.first_date = day
            if self.last_date is None or day > self.last_date:
                self.last_date = day
            self.dates_by_year[day[:4]] += 1


def detect_format(data: object) -> tuple[str, list]:
    """形式の名前と、記録 1 件ごとの要素の一覧を返す。"""
    if isinstance(data, dict):
        if "semanticSegments" in data:
            return "端末から書き出した形式(semanticSegments)", data["semanticSegments"]
        if "timelineObjects" in data:
            return "Semantic Location History(月ごとのファイル)", data["timelineObjects"]
        if "locations" in data:
            return "Records.json(測位点の一覧)", data["locations"]
        return "不明(オブジェクト)", []
    if isinstance(data, list):
        return "不明(配列。iOS から書き出した形式の可能性)", data
    return "不明", []


def kind_counts(items: list) -> Counter:
    """記録 1 件ごとに、どの種類のキー(visit / activity など)を持つかを数える。"""
    kinds: Counter = Counter()
    candidates = (
        "visit",
        "activity",
        "timelinePath",
        "timelineMemory",
        "placeVisit",
        "activitySegment",
    )
    for item in items:
        if not isinstance(item, dict):
            kinds[f"({type_name(item)})"] += 1
            continue
        found = [k for k in candidates if k in item]
        kinds["+".join(found) if found else "(その他)"] += 1
    return kinds


def print_report(src: Path, data: object, inspector: Inspector, show_values: bool) -> None:
    fmt, items = detect_format(data)
    size_mb = src.stat().st_size / 1024 / 1024

    print(f"ファイル: {src.name}({size_mb:.1f} MB)")
    print(f"推定した形式: {fmt}")
    print(f"記録の件数: {len(items)}")
    if items:
        print("記録の種類:")
        for kind, n in kind_counts(items).most_common():
            print(f"  {kind}: {n}")

    if inspector.first_date:
        print(f"期間: {inspector.first_date} 〜 {inspector.last_date}")
        print("年ごとの日時文字列の数:")
        for year in sorted(inspector.dates_by_year):
            print(f"  {year}: {inspector.dates_by_year[year]}")

    print()
    print("キーの構造(パス  出現回数  型  文字列の形 / 値):")
    for path in sorted(inspector.stats):
        if not path:
            continue
        stat = inspector.stats[path]
        types = ",".join(t for t, _ in stat.types.most_common())
        line = f"  {path}  {stat.count}  {types}"
        if stat.shapes:
            line += "  形: " + " | ".join(f'"{s}"' for s in stat.shapes)
        print(line)

        enum_ok = (
            show_values
            and stat.values
            and not stat.has_unsafe_value
            and len(stat.values) <= MAX_ENUM_VALUES
        )
        if enum_ok:
            values = ", ".join(f"{v}({n})" for v, n in stat.values.most_common())
            print(f"      値: {values}")


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Google マップのタイムラインの JSON の形式を調べる"
    )
    parser.add_argument("src", type=Path, help="書き出した JSON ファイル")
    parser.add_argument(
        "--values",
        action="store_true",
        help="大文字と _ だけの定数(WALKING など)で、種類が少ないものは実際の値を出す",
    )
    args = parser.parse_args()

    # Windows の端末(cp932)でも文字化けしないよう、出力は UTF-8 にそろえる
    sys.stdout.reconfigure(encoding="utf-8")
    sys.stderr.reconfigure(encoding="utf-8")
    if not args.src.is_file():
        print(f"ファイルが見つかりません: {args.src}", file=sys.stderr)
        return 1

    # Windows で保存し直したファイルは BOM が付くことがあるので utf-8-sig で読む
    data = json.loads(args.src.read_text(encoding="utf-8-sig"))
    inspector = Inspector()
    inspector.walk(data, "")
    print_report(args.src, data, inspector, args.values)
    return 0


if __name__ == "__main__":
    sys.exit(main())
