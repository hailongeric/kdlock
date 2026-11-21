#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0
"""The cases that show a speed-up, one table: kd with the daemon over native
(and kd without it over native) at 4, 8, 16, 32 and 60 workers.

  final_table.py DATA_DIR

Sources: screen.txt (native p1; kd p2, and p2x for the cases that need
bench/allow/paper.txt), fc1.txt (fs_mark in one tmpfs directory after
learning has converged, mean of 2). A case is listed when kd with the
daemon reaches 1.2 of native at some worker count.
"""
import collections
import statistics
import sys

D = sys.argv[1].rstrip("/") + "/"
NS = (4, 8, 16, 32, 60)
nat, off, on = {}, collections.defaultdict(dict), collections.defaultdict(dict)
for line in open(D + "screen.txt"):
    f = line.split(" | ")[0].split()
    if len(f) < 6:
        continue
    try:
        v = float(f[4])
    except ValueError:
        continue
    c, n = f[2], int(f[3])
    if f[0] == "p1" and f[1] == "native":
        nat[(c, n)] = v
    elif f[0] == "p2" and f[1] == "off":
        off[c][n] = v
    elif f[0] == "p2" and f[1] == "on":
        on[c].setdefault(n, v)
    elif f[0] == "p2x" and f[1] == "on":
        on[c][n] = v          # with paper.txt: replaces the p2 value
fo, fn = collections.defaultdict(list), collections.defaultdict(list)
for line in open(D + "fc1.txt"):
    f = line.split()
    if len(f) >= 4 and f[1][:2] == "on" and f[1] != "on":
        fn[int(f[2])].append(float(f[3]))
    elif len(f) >= 4 and f[1][:3] == "off":
        fo[int(f[2])].append(float(f[3]))
for n in fn:
    on["fsm1d-tmpfs"][n] = statistics.mean(fn[n])
    off["fsm1d-tmpfs"][n] = statistics.mean(fo[n])
r = lambda a, b: "%.2f" % (a / b) if a and b else "-"
rows = []
for c in on:
    best = max((on[c].get(n, 0) / nat[(c, n)] for n in NS if nat.get((c, n))), default=0)
    rows.append((best, c))
print("| case | | " + " | ".join(str(n) for n in NS) + " |")
print("|---|---|" + "---|" * len(NS))
for best, c in sorted(rows, reverse=True):
    if best < 1.2:
        continue
    print("| %s | on/native | %s |" % (c, " | ".join(r(on[c].get(n), nat.get((c, n))) for n in NS)))
    print("| | off/native | %s |" % " | ".join(r(off[c].get(n), nat.get((c, n))) for n in NS))
print()
print("under 1.2 at every count: " + ", ".join("%s (%.2f)" % (c, b) for b, c in sorted(rows, reverse=True) if b < 1.2))
