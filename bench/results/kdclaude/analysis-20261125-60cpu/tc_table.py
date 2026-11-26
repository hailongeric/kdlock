#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0
"""tc_table.py RUNS.txt: tc_ab.sh points as a table, Native / kd / TCLock per
case and worker count, with kd's delegation counters."""
import collections, sys
v = {}; d = {}
for l in open(sys.argv[1]):
    if " | " not in l and " run " not in l:
        continue
    h, _, st = l.partition(" | ")
    p = h.split()
    if len(p) < 6 or p[1] != "run":
        continue
    b, c, n, r = p[2], p[3], int(p[4]), float(p[5] or 0)
    t = st.split()
    v[(c, n, b)] = r
    d[(c, n, b)] = {t[i]: int(t[i + 1]) for i in range(0, len(t) - 1, 2)}
cases = sorted({k[0] for k in v}, key=lambda c: ["lock1", "lock2", "dup1", "open1", "open2", "sqlite"].index(c))
print("| case | N | Native | kd | TCLock | kd/Native | TCLock/Native | kd/TCLock | kd: delegated, handbacks, hb_region, done_in_region |")
print("|---|---|---|---|---|---|---|---|---|")
for c in cases:
    for n in sorted({k[1] for k in v if k[0] == c}):
        na, kd, tc = v.get((c, n, "native")), v.get((c, n, "kd")), v.get((c, n, "tclock"))
        f = lambda x: "%.3g" % x if x else "-"
        q = lambda a, b: "%.2f" % (a / b) if a and b else "-"
        k = d.get((c, n, "kd"), {})
        print("| %s | %d | %s | %s | %s | %s | %s | %s | %s, %s, %s, %s |" % (c, n, f(na), f(kd), f(tc), q(kd, na), q(tc, na), q(kd, tc),
              k.get("delegated", 0), k.get("handback", 0), k.get("hb_region", 0), k.get("done_in_region", 0)))
