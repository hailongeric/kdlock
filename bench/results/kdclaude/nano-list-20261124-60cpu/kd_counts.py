#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0
"""kd_counts.py GRID.jsonl: per profile and worker count, the kd runs'
share of write sections delegated, handbacks and sections per session
(run_grid.py kd_delta), and whether every backend's data oracle passed."""
import collections, json, sys

kd = {}
bad = collections.Counter()
for line in open(sys.argv[1]):
    r = json.loads(line)
    key = (r["profile"], r["workers"])
    if not r["ok"]:
        bad[(key, r["backend"])] += 1
    if r["backend"] == "kd":
        d = r.get("kd_delta", {})
        kd[key] = (d.get("delegated", 0), d.get("handback", 0), d.get("sessions", 0), r.get("writes", 0))
print("| profile | N | delegated / writes | handback | sections per session |")
print("|---|---|---|---|---|")
for (p, n), (dl, hb, ss, w) in sorted(kd.items()):
    print("| %s | %d | %.2f | %d | %s |" % (p, n, dl / w if w else 0, hb, "%.0f" % (dl / ss) if ss else "-"))
print()
print("oracle failures:", dict(bad) if bad else "none")
