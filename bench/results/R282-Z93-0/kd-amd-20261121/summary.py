#!/usr/bin/env python3
# summary.py RUNS: tables of the AMD round from the runs.txt lines of its tags (data/runs.txt).
# Per benchmark and worker count: native (a1 a2), kd off (o1 o2), kd on (n1 n2) as the mean of
# the runs, on/native, off/native, and the delegated / handback / hb_region / done_in_region
# counts of the on runs (summed over the two runs; the counters are differences of the
# kdlock_stats values before and after the point).
import sys
from collections import defaultdict
C = "delegated handback hb_frontier hb_miss offered plain sessions hb_region done_in_region".split()
TAGS = {"native": ["a1", "a2"], "off": ["o1", "o2"], "on": ["n1", "n2"]}
val = defaultdict(list)
cnt = defaultdict(lambda: defaultdict(int))
for l in open(sys.argv[1]):
    parts = l.split("|")
    f = parts[0].split()
    if len(f) < 7:
        continue
    tag, mode, bench, var, n, v = f[:6]
    if not any(tag in t for t in TAGS.values()):
        continue
    key = (bench, var, int(n))
    val[(mode, key)].append(float(v))
    if mode == "on" and len(parts) >= 3:
        b, a = parts[1].split(), parts[2].split()
        if len(a) == len(C) and len(b) == len(C):
            for i, c in enumerate(C):
                cnt[key][c] += int(a[i]) - int(b[i])
mean = lambda x: sum(x) / len(x) if x else float("nan")
keys = sorted({k for (_, k) in val})
cur = None
for k in keys:
    if k[:2] != cur:
        cur = k[:2]
        unit = "jobs/hour" if k[0] == "psearchy" else "ops/s"
        print(f"\n### {k[0]} {k[1]} ({unit}, mean of 2 runs; each run in brackets)\n")
        print("| N | native | kd off | kd on | off/native | on/native | delegated | handback | hb_region | done_in_region |")
        print("| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |")
    r = {m: val.get((m, k), []) for m in TAGS}
    nat = mean(r["native"])
    fmt = lambda x: f"{x:,.0f}" if x >= 100 else f"{x:.1f}"
    cell = lambda m: f"{fmt(mean(r[m]))} ({' / '.join(fmt(x) for x in r[m])})" if r[m] else "-"
    ratio = lambda m: f"{mean(r[m]) / nat:.2f}" if r[m] and nat else "-"
    c = cnt.get(k, {})
    print(f"| {k[2]} | {cell('native')} | {cell('off')} | {cell('on')} | {ratio('off')} | {ratio('on')} | "
          f"{c.get('delegated', 0):,} | {c.get('handback', 0):,} | {c.get('hb_region', 0):,} | {c.get('done_in_region', 0):,} |")
