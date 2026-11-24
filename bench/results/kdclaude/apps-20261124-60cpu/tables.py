#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0
"""tables.py RUNS NATIVE_TAG KD_TAG: native (its own boot), kd off and kd on
(one boot) per application and worker count, the ratios and the kd-on
point's delegated and handed-back sections and sections per session."""
import collections, sys

APPS = ("wis", "fxmark", "apache", "leveldb", "metis", "udp", "futex")
nt, kt = sys.argv[2], sys.argv[3]
tags = {nt + "-native": "nat", kt + "-off": "off", kt + "-on": "on"}
v = collections.defaultdict(dict); cnt = {}; unit = {}
for l in open(sys.argv[1], errors="replace"):
    a = l.split(" | "); p = a[0].split()
    if len(p) < 6 or p[0] not in tags:
        continue
    m = tags[p[0]]
    if p[2] in APPS:
        case, n, val, u = p[2] + " " + p[3], p[4], p[5], p[6]
    else:
        case, n, val, u = p[2], p[3], p[4], p[5]
    try:
        x, n = float(val), int(n)
    except ValueError:
        continue
    v[(case, n)][m] = x; unit[case] = u
    if m == "on" and len(a) >= 3:
        try:
            s0 = [int(t) for t in a[1].split()]; s1 = [int(t) for t in a[2].split()]
            cnt[(case, n)] = [s1[i] - s0[i] for i in range(min(len(s0), len(s1)))]
        except ValueError:
            pass
print("| case | N | native | kd off | kd on | off/nat | on/nat | on/off | delegated | handback | sections/session |")
print("|---|---|---|---|---|---|---|---|---|---|---|")
for key in sorted(v):
    case, n = key
    x = v[key]
    lower = unit.get(case) == "s"
    rr = lambda a, b: "%.2f" % ((b / a) if lower else (a / b)) if a and b else "-"
    c = cnt.get(key, [0] * 9)
    sess = c[6] if len(c) > 6 else 0
    print("| %s | %d | %.4g | %.4g | %.4g | %s | %s | %s | %d | %d | %s |" % (
        case, n, x.get("nat", 0), x.get("off", 0), x.get("on", 0), rr(x.get("off"), x.get("nat")),
        rr(x.get("on"), x.get("nat")), rr(x.get("on"), x.get("off")), c[0] if c else 0, c[1] if len(c) > 1 else 0,
        "%.0f" % (c[0] / sess) if sess else "-"))
