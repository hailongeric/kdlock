#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0
"""Tables of the final round: every case at 14 worker counts, two runs.

  final_tables.py DATA_DIR [--csv FILE]

DATA_DIR holds grid-runs.txt (app_grid.sh), ldb-runs.txt (ivm_apps.sh) and
screen.txt (cases.sh) with the rounds fr1 and fr2 in the modes native, off
and on, and the rounds fr3 and fr4 of on_recheck.sh. "kd on" is fr3 and fr4,
the delegated passes with the per-CPU lock bytes read after every step; the
first delegated passes (fr1, fr2, a lock byte set at their end) are the
mode "on-first" of the CSV. Per case one table: for each worker count the two native runs and
their mean, kd without the daemon and kd with it (mean of the two runs),
and the ratios of the means to native. Metis reports a time, so its ratios
are native time over kd time (above 1: kd is faster, as everywhere else).
With --csv all single runs go to FILE: case, unit, workers, mode, run1, run2.
"""
import collections
import statistics
import sys

d = sys.argv[1].rstrip("/") + "/"
NS = [1, 2, 4, 6, 8, 12, 16, 24, 32, 40, 48, 56, 60, 64]
val = collections.defaultdict(lambda: collections.defaultdict(dict))   # case -> (mode, n) -> {round: v}
unit, order = {}, []


def add(case, u, mode, n, rnd, v):
    if rnd in ("fr3", "fr4"):
        rnd = "fr%d" % (int(rnd[2]) - 2)
    elif mode == "on":
        mode = "on-first"
    if case not in unit:
        unit[case] = u
        order.append(case)
    if v > 0:
        val[case][(mode, n)][rnd] = v


def num(x):
    try:
        return float(x)
    except ValueError:
        return 0.0


for fn in ("grid-runs.txt", "ldb-runs.txt"):
    try:
        f = open(d + fn)
    except OSError:
        continue
    for line in f:
        p = line.split(" | ")[0].split()
        if len(p) < 7 or p[0] not in ("fr1", "fr2", "fr3", "fr4"):
            continue
        add("%s %s" % (p[2], p[3]), p[6], p[1], int(p[4]), p[0], num(p[5]))
try:
    for line in open(d + "screen.txt"):
        p = line.split(" | ")[0].split()
        if len(p) < 6 or p[0] not in ("fr1", "fr2", "fr3", "fr4"):
            continue
        add(p[2], p[5], p[1], int(p[3]), p[0], num(p[4]))
except OSError:
    pass

csv = open(sys.argv[sys.argv.index("--csv") + 1], "w") if "--csv" in sys.argv else None
if csv:
    csv.write("case,unit,workers,mode,run1,run2\n")
g = lambda x: "%.4g" % x if x else "-"
for case in order:
    if not val[case]:
        continue
    v, lower = val[case], unit[case] == "s"
    print("### %s (%s%s)\n" % (case, unit[case], ", lower is better" if lower else ""))
    print("| workers | native 1 | native 2 | native | kd off | kd on | off/native | on/native | on/off |")
    print("|---|---|---|---|---|---|---|---|---|")
    for n in NS:
        m = {}
        for mode in ("native", "off", "on", "on-first"):
            r = v.get((mode, n), {})
            m[mode] = statistics.mean(r.values()) if r else 0
            if csv and (r or mode != "on-first"):
                csv.write("%s,%s,%d,%s,%s,%s\n" % (case, unit[case], n, mode, g(r.get("fr1", 0)), g(r.get("fr2", 0))))
        ratio = (lambda a, b: "%.2f" % ((b / a) if lower else (a / b)) if a and b else "-")
        r = v.get(("native", n), {})
        print("| %d | %s | %s | %s | %s | %s | %s | %s | %s |" % (
            n, g(r.get("fr1", 0)), g(r.get("fr2", 0)), g(m["native"]), g(m["off"]), g(m["on"]),
            ratio(m["off"], m["native"]), ratio(m["on"], m["native"]), ratio(m["on"], m["off"])))
    print()
