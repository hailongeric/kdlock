#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0
"""tables.py RUNS NATIVE_TAG KD_TAG: per case and worker count native, kd
off and kd on (each pass one run per point; native in its own boot on
kdnat21, off and on in one boot), the ratios, and the counters of the "on"
point (sections delegated, handed back, frontiers, misses, sections per
session). Then per case: the worker count of the native peak and how far
native, off and on fall from their own peaks at the largest worker count."""
import collections, sys

APPS = ("wis", "fxmark", "apache", "leveldb", "metis", "udp", "futex")


def load(path, tags):
    v = collections.defaultdict(dict); cnt = {}; unit = {}
    for l in open(path, errors="replace"):
        a = l.split(" | "); p = a[0].split()
        if len(p) < 6 or p[0] not in tags:
            continue
        mode = tags[p[0]]
        if len(p) >= 7 and p[2] in APPS:
            case, n, val, u = p[2] + " " + p[3], p[4], p[5], p[6]
        else:
            case, n, val, u = p[2], p[3], p[4], p[5]
        try:
            x, n = float(val), int(n)
        except ValueError:
            continue
        v[(case, n)][mode] = x; unit[case] = u
        if mode == "on" and len(a) >= 3:
            try:
                s0 = [int(t) for t in a[1].split()]; s1 = [int(t) for t in a[2].split()]
                cnt[(case, n)] = [s1[i] - s0[i] for i in range(min(len(s0), len(s1)))]
            except ValueError:
                pass
    return v, cnt, unit


nt, kt = sys.argv[2], sys.argv[3]
v, cnt, unit = load(sys.argv[1], {nt + "-native": "nat", kt + "-off": "off", kt + "-on": "on"})
print("| case | N | native | kd off | kd on | off/nat | on/nat | on/off | delegated | handback | frontier | miss | sections/session |")
print("|---|---|---|---|---|---|---|---|---|---|---|---|---|")
for key in sorted(v):
    case, n = key
    lower = unit.get(case) == "s"
    rr = lambda a, b: "%.2f" % ((b / a) if lower else (a / b)) if a and b else "-"
    x = v[key]
    c = cnt.get(key, [0] * 9)
    sess = c[6] if len(c) > 6 else 0
    print("| %s | %d | %.4g | %.4g | %.4g | %s | %s | %s | %d | %d | %d | %d | %s |" % (
        case, n, x.get("nat", 0), x.get("off", 0), x.get("on", 0),
        rr(x.get("off"), x.get("nat")), rr(x.get("on"), x.get("nat")), rr(x.get("on"), x.get("off")),
        c[0], c[1], c[2], c[3], "%.0f" % (c[0] / sess) if sess else "-"))
print()
print("| case | native peak at N | native at max N / its peak | off at max N / its peak | on at max N / its peak | on/native at max N |")
print("|---|---|---|---|---|---|")
cases = sorted({c for c, _ in v})
for case in cases:
    ns = sorted(n for c, n in v if c == case and n > 0)
    if not ns:
        continue
    lower = unit.get(case) == "s"
    def series(m):
        return {n: v[(case, n)].get(m) for n in ns if v[(case, n)].get(m)}
    out = []
    for m in ("nat", "off", "on"):
        s = series(m)
        if not s:
            out.append("-"); continue
        best = min(s.values()) if lower else max(s.values())
        last = s.get(ns[-1])
        out.append("%.2f" % ((best / last) if lower else (last / best)) if last else "-")
    s = series("nat")
    peak = (min(s, key=s.get) if lower else max(s, key=s.get)) if s else "-"
    a, b = v[(case, ns[-1])].get("on"), v[(case, ns[-1])].get("nat")
    ratio = "%.2f" % ((b / a) if lower else (a / b)) if a and b else "-"
    print("| %s | %s | %s | %s | %s | %s |" % (case, peak, out[0], out[1], out[2], ratio))
