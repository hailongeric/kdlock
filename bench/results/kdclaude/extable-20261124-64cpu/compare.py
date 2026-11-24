#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0
"""compare.py OLD_RUNS NEW_RUNS OLD_TAG NEW_TAG: kd off, kd on and on/off
per case and worker count of two analysis.sh passes (each its own boot and
kernel), with the counters of the new "on" point: sections delegated and
handed back, frontiers, misses and sections per session."""
import collections, sys


def load(path, tag):
    v = collections.defaultdict(dict); cnt = {}; unit = {}
    for l in open(path):
        a = l.split(" | "); p = a[0].split()
        if len(p) < 6 or p[0] not in (tag + "-off", tag + "-on"):
            continue
        mode = p[0][len(tag) + 1:]
        if len(p) >= 7 and p[2] in ("wis", "fxmark", "apache", "leveldb", "metis", "udp"):
            case, n, val, u = p[2] + " " + p[3], p[4], p[5], p[6]
        else:
            case, n, val, u = p[2], p[3], p[4], p[5]
        try:
            x, n = float(val), int(n)
        except ValueError:
            continue
        v[(case, n)][mode] = x; unit[case] = u
        if mode == "on" and len(a) >= 3:
            s0 = [int(t) for t in a[1].split()]; s1 = [int(t) for t in a[2].split()]
            cnt[(case, n)] = [s1[i] - s0[i] for i in range(min(len(s0), len(s1)))]
    return v, cnt, unit


ov, _, unit = load(sys.argv[1], sys.argv[3])
nv, cnt, unit2 = load(sys.argv[2], sys.argv[4])
unit.update(unit2)
print("| case | N | off %s | on %s | on/off %s | off %s | on %s | on/off %s | delegated | handback | frontier | miss | sections/session |" %
      ((sys.argv[3],) * 3 + (sys.argv[4],) * 3))
print("|---|---|---|---|---|---|---|---|---|---|---|---|---|")
for key in sorted(set(ov) | set(nv)):
    case, n = key
    lower = unit.get(case) == "s"
    rr = lambda a, b: "%.2f" % ((b / a) if lower else (a / b)) if a and b else "-"
    o, nw = ov.get(key, {}), nv.get(key, {})
    c = cnt.get(key, [0] * 9)
    sess = c[6] if len(c) > 6 else 0
    print("| %s | %d | %.4g | %.4g | %s | %.4g | %.4g | %s | %d | %d | %d | %d | %s |" % (
        case, n, o.get("off", 0), o.get("on", 0), rr(o.get("on"), o.get("off")),
        nw.get("off", 0), nw.get("on", 0), rr(nw.get("on"), nw.get("off")),
        c[0], c[1], c[2], c[3], "%.0f" % (c[0] / sess) if sess else "-"))
