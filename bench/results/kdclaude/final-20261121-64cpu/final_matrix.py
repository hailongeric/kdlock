#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0
"""Ratio matrices of the final round from the CSV of final_tables.py.

  final_matrix.py data/final-runs.csv

Three tables, case by worker count: kd on / native, kd off / native and
kd on / kd off, each from the means of the two runs. A time (Metis) is
inverted, so above 1 always means kd is faster.
"""
import collections
import csv
import sys

NS = [1, 2, 4, 6, 8, 12, 16, 24, 32, 40, 48, 56, 60, 64]
v = collections.defaultdict(dict)
unit, order = {}, []
for r in csv.DictReader(open(sys.argv[1])):
    c = r["case"]
    if c not in unit:
        unit[c] = r["unit"]
        order.append(c)
    xs = [float(r[k]) for k in ("run1", "run2") if r[k] != "-"]
    if xs:
        v[c][(r["mode"], int(r["workers"]))] = sum(xs) / len(xs)


def ratio(c, a, b, n):
    x, y = v[c].get((a, n)), v[c].get((b, n))
    if not x or not y:
        return "-"
    return "%.2f" % (y / x if unit[c] == "s" else x / y)


for a, b in (("on", "native"), ("off", "native"), ("on", "off")):
    print("#### kd %s / %s\n" % (a, "native" if b == "native" else "kd off"))
    print("| case | " + " | ".join(str(n) for n in NS) + " |")
    print("|---|" + "---|" * len(NS))
    for c in order:
        if v[c]:
            print("| %s | " % c + " | ".join(ratio(c, a, b, n) for n in NS) + " |")
    print()
