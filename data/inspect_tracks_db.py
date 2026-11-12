#!/usr/bin/env python3
"""Android 実機から取り出したアプリの DB(sanpo.sqlite)の、軌跡の型と数値の傾向を調べる。

アプリが端末内 DB(drift / SQLite)に保存した軌跡(tracks / track_points)が、
定義(frontend/lib/core/database/app_database.dart)どおりの型で入っているか、
測位の間隔・精度・速度などがどんな値になっているかを確かめるために使う。
結果は docs/experiments/android-track-data.md に記録している。

場所を特定できる値は出さない。座標・高度(土地の高さから地域が絞れる)・geohash・
日時と時間帯・ID・スポットの名前と件数は出さず、型・件数・統計量だけを出す。
距離は点どうしの間で計算した値(合計・1 歩ごと)だけを出す。

DB は WAL モードなので、`sanpo.sqlite` と同じ場所に `-wal` / `-shm` も置く
(まだ本体に書き込まれていない記録が WAL に残っている)。開くときに元のファイルが
書き換わらないよう、一時フォルダにコピーしてから読む。

前提:
    - 標準ライブラリだけで動く(Python 3.10 以上)
    - 取り出したファイルは data/private/ に置く(.gitignore で除外している)
    - 取り出し方(デバッグビルドで入れたアプリのみ):
        adb exec-out run-as dev.sanpoplus.app cat app_flutter/sanpo.sqlite > private/android/sanpo.sqlite
        (sanpo.sqlite-wal / sanpo.sqlite-shm も同じように取り出す)

使い方:
    python -I inspect_tracks_db.py private/android/sanpo.sqlite
"""

import math
import shutil
import sqlite3
import sys
import tempfile
from pathlib import Path

sys.stdout.reconfigure(encoding="utf-8")


def quantiles(xs, name, unit):
    xs = sorted(xs)
    if not xs:
        print(f"  {name}: なし")
        return
    p = lambda r: xs[min(len(xs) - 1, int(len(xs) * r))]
    print(f"  {name}: 件数={len(xs)} 最小={xs[0]:.1f} 中央値={p(.5):.1f} "
          f"90%={p(.9):.1f} 99%={p(.99):.1f} 最大={xs[-1]:.1f} ({unit})")


def distance_m(a, b):
    """2 点間の距離(m)。haversine。"""
    r = 6_371_000
    la1, lo1, la2, lo2 = map(math.radians, (*a, *b))
    h = (math.sin((la2 - la1) / 2) ** 2
         + math.cos(la1) * math.cos(la2) * math.sin((lo2 - lo1) / 2) ** 2)
    return 2 * r * math.asin(math.sqrt(h))


def inspect(c):
    print("journal_mode:", c.execute("pragma journal_mode").fetchone()[0])
    print("user_version(schemaVersion):", c.execute("pragma user_version").fetchone()[0])
    print("integrity_check:", c.execute("pragma integrity_check").fetchone()[0])

    print("\n## テーブルと列の型(宣言 / 実際に入っている型ごとの行数)")
    tables = [r[0] for r in c.execute(
        "select name from sqlite_master where type='table' order by name")]
    for t in tables:
        # スポットの件数はエリアの手がかりになるので、軌跡のテーブルだけ件数を出す
        n = c.execute(f'select count(*) from "{t}"').fetchone()[0]
        print(f"### {t}" + (f"({n} 行)" if t in ("tracks", "track_points") else ""))
        for _, name, decl, notnull, _, pk in c.execute(f'pragma table_info("{t}")').fetchall():
            types = dict(c.execute(
                f'select typeof("{name}"), count(*) from "{t}" group by 1').fetchall())
            if t not in ("tracks", "track_points"):
                types = sorted(types)
            print(f"  {name:12} 宣言={decl or '-':8} notnull={notnull} pk={pk} 実際={types}")
    print("索引:", [r[0] for r in c.execute(
        "select name from sqlite_master where type='index' and sql is not null order by name")])

    print("\n## tracks")
    print("  source ごとの件数:", c.execute(
        "select source, count(*) from tracks group by 1").fetchall())
    print("  ended_at が null:", c.execute(
        "select count(*) from tracks where ended_at is null").fetchone()[0])
    print("  日時の桁数(10 桁なら UNIX 秒、13 桁ならミリ秒):", c.execute(
        "select length(cast(recorded_at as text)), count(*) from track_points group by 1").fetchall())
    print("  点の採番の最大(sqlite_sequence):", c.execute(
        "select seq from sqlite_sequence where name='track_points'").fetchone())

    print("\n## 軌跡ごと(開始順の連番。ID・日時は出さない)")
    steps, gaps = [], []
    tracks = c.execute("select id, started_at, ended_at from tracks order by started_at").fetchall()
    for i, (tid, started, ended) in enumerate(tracks, 1):
        pts = c.execute("select recorded_at, lat, lon from track_points "
                        "where track_id=? order by recorded_at", (tid,)).fetchall()
        g = [b[0] - a[0] for a, b in zip(pts, pts[1:])]
        s = [distance_m(a[1:], b[1:]) for a, b in zip(pts, pts[1:])]
        gaps += g
        steps += s
        length = "未終了" if ended is None else f"{(ended - started) / 60:.1f} 分"
        print(f"  #{i}: 点={len(pts)} 長さ={length} 距離={sum(s):.0f} m")

    print("\n## track_points の値の傾向")
    quantiles(gaps, "測位の間隔", "秒")
    quantiles(steps, "前の点からの距離", "m")
    quantiles([r[0] for r in c.execute("select accuracy from track_points")], "accuracy", "m")
    quantiles([r[0] for r in c.execute(
        "select speed from track_points where speed is not null")], "speed", "m/s")
    for col in ("altitude", "speed"):
        null = c.execute(f"select count(*) from track_points where {col} is null").fetchone()[0]
        zero = c.execute(f"select count(*) from track_points where {col} = 0").fetchone()[0]
        print(f"  {col}: null={null} 0 ちょうど={zero}")
    print("  同じ軌跡・同じ時刻の重複:", c.execute(
        "select count(*) from (select 1 from track_points group by track_id, recorded_at "
        "having count(*) > 1)").fetchone()[0])
    print("  緯度経度が範囲外:", c.execute(
        "select count(*) from track_points where lat not between -90 and 90 "
        "or lon not between -180 and 180").fetchone()[0])


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    src = Path(sys.argv[1])
    with tempfile.TemporaryDirectory() as tmp:
        for suffix in ("", "-wal", "-shm"):
            f = src.with_name(src.name + suffix)
            if f.exists():
                shutil.copy(f, Path(tmp) / f.name)
            elif suffix == "-wal":
                print("注意: -wal がないので、WAL に残っている記録は読めない")
        con = sqlite3.connect(Path(tmp) / src.name)
        try:
            inspect(con.cursor())
        finally:
            con.close()


if __name__ == "__main__":
    main()
