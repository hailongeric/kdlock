#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0
"""Ratios of allow_all.sh and rule_sweep.sh (kdall30) to kd off of the same boot.

  aa_tables.py DATA_DIR

aa0 = off, aa2 = no allow list (deny list on), aa1 = allow lists; sw-off
and sw-E-S-K = the sweep (kd_deleg_enter, kd_deleg_enter_sleep,
kd_deleg_streak). The last rows of the trial give the final round's on/off
(old rule, kdall27) for comparison. Only the last value of a tag/case/N
counts (an earlier interrupted run used the same tags).
"""
import collections, csv, sys
d = sys.argv[1].rstrip("/") + "/"
v = collections.defaultdict(dict); unit = {}; order = []
def add(case, tag, n, x, u):
    if case not in unit: unit[case] = u; order.append(case)
    if x > 0: v[case][(tag, n)] = x
for fn, kind in (("aa-grid-runs.txt", 0), ("aa-ldb-runs.txt", 0), ("aa-screen.txt", 1)):
    for l in open(d + fn):
        p = l.split(" | ")[0].split()
        try:
            if kind == 0: add(p[2] + " " + p[3], p[0], int(p[4]), float(p[5]), p[6])
            else: add(p[2], p[0], int(p[3]), float(p[4]), p[5])
        except (ValueError, IndexError): pass
old = collections.defaultdict(dict)
for r in csv.DictReader(open(d + "final-runs.csv")):
    if r["run1"] != "-" and r["run2"] != "-":
        old[r["case"]][(r["mode"], int(r["workers"]))] = (float(r["run1"]) + float(r["run2"])) / 2
def ratio(c, a, b):
    if not a or not b: return "-"
    return "%.2f" % (b / a if unit[c] == "s" else a / b)
NS = (8, 16, 32, 48, 64)
print("### Trial: on/off in one boot of kdall30 (stricter rule 6/6/3)\n")
print("| case | " + " | ".join("all %d" % n for n in NS) + " | " + " | ".join("lists %d" % n for n in NS) + " | " + " | ".join("old %d" % n for n in NS) + " |")
print("|---|" + "---|" * 15)
for c in order:
    if not any(t == "aa0" for t, _ in v[c]): continue
    a = [ratio(c, v[c].get(("aa2", n)), v[c].get(("aa0", n))) for n in NS]
    l = [ratio(c, v[c].get(("aa1", n)), v[c].get(("aa0", n))) for n in NS]
    o = [ratio(c, old[c].get(("on", n)), old[c].get(("off", n))) for n in NS]
    print("| %s | %s | %s | %s |" % (c, " | ".join(a), " | ".join(l), " | ".join(o)))
tags = [t for t in dict.fromkeys(t for c in v for t, _ in v[c]) if t.startswith("sw-") and t != "sw-off"]
SN = (4, 8, 16, 32, 64)
print("\n### Sweep: on/off (sw-off) per setting enter-sleep-streak\n")
print("| case | setting | " + " | ".join(str(n) for n in SN) + " |")
print("|---|---|" + "---|" * len(SN))
for c in order:
    if not any(t == "sw-off" for t, _ in v[c]): continue
    for t in tags:
        print("| %s | %s | %s |" % (c, t[3:], " | ".join(ratio(c, v[c].get((t, n)), v[c].get(("sw-off", n))) for n in SN)))
