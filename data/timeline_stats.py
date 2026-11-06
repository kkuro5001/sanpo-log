#!/usr/bin/env python3
"""Google マップのタイムライン(semanticSegments 形式)の数値の傾向を集計する。

inspect_timeline.py がキーの構造を調べるのに対し、こちらは取り込み処理の設計に使う数字
(timelinePath の点の間隔、区間の長さ、visit の重なり、rawSignals の精度など)を出す。
結果は docs/experiments/google-timeline-format.md に記録している。

個人情報を出さないため、座標・場所の ID・個々の時刻は出さず、件数と統計量だけを出す。

前提:
    - 端末から書き出した semanticSegments 形式のファイルだけに対応する
    - 書き出したファイルは data/private/ に置く(.gitignore で除外している)

使い方:
    python timeline_stats.py private/Timeline.json
"""

import json
import statistics as st
import sys
from collections import Counter
from datetime import datetime
sys.stdout.reconfigure(encoding="utf-8")
d = json.load(open(sys.argv[1], encoding="utf-8-sig"))
segs = d["semanticSegments"]
T = datetime.fromisoformat
def q(xs, name):
    xs = sorted(xs)
    if not xs: print(name, "なし"); return
    p = lambda r: xs[min(len(xs)-1, int(len(xs)*r))]
    print(f"{name}: n={len(xs)} min={xs[0]:.1f} p50={p(.5):.1f} p90={p(.9):.1f} max={xs[-1]:.1f}")
def kind(s):
    return next(k for k in ("visit","activity","timelinePath") if k in s)
print("UTCオフセット:", Counter(s["startTime"][-6:] for s in segs))
print("オフセット分を持つ:", Counter((kind(s), "startTimeTimezoneUtcOffsetMinutes" in s) for s in segs))
print("並び順が startTime 昇順か:", all(T(a["startTime"]) <= T(b["startTime"]) for a,b in zip(segs, segs[1:])))
days = {s["startTime"][:10] for s in segs}; print("記録のある日数:", len(days))
tp = [s for s in segs if "timelinePath" in s]
q([(T(s["endTime"])-T(s["startTime"])).total_seconds()/60 for s in tp], "timelinePath 区間の長さ(分)")
q([len(s["timelinePath"]) for s in tp], "timelinePath 1 区間の点の数")
gaps=[]
for s in tp:
    ts=[T(p["time"]) for p in s["timelinePath"]]
    gaps += [(b-a).total_seconds() for a,b in zip(ts,ts[1:])]
q(gaps, "timelinePath 点の間隔(秒)")
print("点の時刻が区間内:", all(T(s["startTime"])<=T(p["time"])<=T(s["endTime"]) for s in tp for p in s["timelinePath"]))
act=[s for s in segs if "activity" in s]
def covered(a):
    a0,a1=T(a["startTime"]),T(a["endTime"])
    return any(T(t["startTime"])<a1 and a0<T(t["endTime"]) for t in tp)
print("activity と時間が重なる timelinePath がある:", Counter(covered(a) for a in act))
q([(T(s["endTime"])-T(s["startTime"])).total_seconds()/60 for s in act], "activity の長さ(分)")
w=[s for s in act if s["activity"]["topCandidate"]["type"]=="WALKING"]
q([s["activity"]["distanceMeters"] for s in w], "WALKING の距離(m)")
q([(T(s["endTime"])-T(s["startTime"])).total_seconds()/60 for s in w], "WALKING の長さ(分)")
q([s["activity"]["topCandidate"]["probability"] for s in act], "activity の確からしさ")
vis=[s for s in segs if "visit" in s]
q([(T(s["endTime"])-T(s["startTime"])).total_seconds()/60 for s in vis], "visit の長さ(分)")
print("visit の hierarchyLevel:", Counter(s["visit"]["hierarchyLevel"] for s in vis))
q([s["visit"]["probability"] for s in vis], "visit の確からしさ")
# visit 同士の時間の重なり(hierarchyLevel が違う visit が同時刻にあるか)
vs=sorted(vis,key=lambda s:T(s["startTime"]))
ov=sum(1 for a,b in zip(vs,vs[1:]) if T(b["startTime"])<T(a["endTime"]))
print("時間が重なる visit の組(隣どうし):", ov)
raw=d["rawSignals"]; pos=[r["position"] for r in raw if "position" in r]
print("rawSignals の期間:", min(p["timestamp"] for p in pos)[:10], "〜", max(p["timestamp"] for p in pos)[:10])
q([p["accuracyMeters"] for p in pos], "rawSignals position の精度(m)")
print("source ごとの精度 p50:", {k: st.median([p["accuracyMeters"] for p in pos if p["source"]==k]) for k in {p["source"] for p in pos}})
# 直近 30 日(rawSignals がある期間)の散歩の中に、点がいくつ入っているか
import bisect
raw_times = sorted(T(p["timestamp"]) for p in pos)
path_times = sorted(T(p["time"]) for s in tp for p in s["timelinePath"])
def count_between(arr, a, b):
    return bisect.bisect_right(arr, b) - bisect.bisect_left(arr, a)
recent = [s for s in w if T(s["startTime"]) >= raw_times[0]]
print("直近30日の散歩:", len(recent))
for name, arr in (("timelinePath", path_times), ("rawSignals", raw_times)):
    counts = [count_between(arr, T(s["startTime"]), T(s["endTime"])) for s in recent]
    q(counts, f"散歩 1 回の {name} の点の数")
    print(f"  点が 0 個の散歩: {sum(c == 0 for c in counts)}")
