#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0
"""tables.py DATA_DIR [FINAL_CSV]: kd off, kd on and on/off per case and
worker count of analysis.sh a1, with the sections delegated and handed back
during the "on" point; native from the final round's CSV (another boot,
kdnat21) as a reference."""
import collections, csv, sys
d = sys.argv[1].rstrip("/") + "/"
v = collections.defaultdict(dict); cnt = {}; unit = {}
for l in open(d + "runs.txt"):
    a = l.split(" | "); p = a[0].split()
    if len(p) < 6:
        continue
    tag = p[0]
    if tag not in ("a1-off", "a1-on"):
        continue
    if len(p) >= 7 and p[2] in ("wis", "fxmark", "apache", "leveldb", "metis"):
        case, n, val, u = p[2] + " " + p[3], p[4], p[5], p[6]
    else:
        case, n, val, u = p[2], p[3], p[4], p[5]
    try:
        x, n = float(val), int(n)
    except ValueError:
        continue
    v[(case, n)][tag] = x; unit[case] = u
    if tag == "a1-on" and len(a) >= 3:
        s0 = [int(t) for t in a[1].split()]; s1 = [int(t) for t in a[2].split()]
        cnt[(case, n)] = [s1[i] - s0[i] for i in range(min(len(s0), len(s1)))]
nat = collections.defaultdict(dict)
if len(sys.argv) > 2:
    for r in csv.DictReader(open(sys.argv[2])):
        if r["mode"] == "native" and r["run1"] != "-" and r["run2"] != "-":
            nat[r["case"]][int(r["workers"])] = (float(r["run1"]) + float(r["run2"])) / 2
print("| case | N | native* | kd off | kd on | off/nat | on/nat | on/off | delegated | handback | frontier | miss |")
print("|---|---|---|---|---|---|---|---|---|---|---|---|")
for (case, n) in sorted(v):
    o, on = v[(case, n)].get("a1-off"), v[(case, n)].get("a1-on")
    na = nat.get(case, {}).get(n)
    lower = unit[case] == "s"
    rr = lambda a, b: "%.2f" % ((b / a) if lower else (a / b)) if a and b else "-"
    c = cnt.get((case, n), [0] * 4)
    print("| %s | %d | %s | %.4g | %.4g | %s | %s | %s | %d | %d | %d | %d |" % (
        case, n, "%.4g" % na if na else "-", o or 0, on or 0, rr(o, na), rr(on, na), rr(on, o),
        c[0], c[1], c[2], c[3]))
