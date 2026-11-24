#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0
"""tables.py RUNS TAG: kd off, A (user accesses in the copy) and B (stac a
frontier) per case and worker count of ua_ab.sh, one boot, with sections
delegated and handed back and sections per session of A and B."""
import collections, sys

APPS = ("wis", "fxmark", "apache", "leveldb", "metis", "udp", "futex")
tag = sys.argv[2]
modes = {tag + "-off": "off", tag + "-A": "A", tag + "-B": "B"}
v = collections.defaultdict(dict); cnt = {}; unit = {}; extra = {}
for l in open(sys.argv[1], errors="replace"):
    a = l.split(" | "); p = a[0].split()
    if len(p) < 6 or p[0] not in modes:
        continue
    m = modes[p[0]]
    if p[2] in APPS:
        case, n, val, u = p[2] + " " + p[3], p[4], p[5], p[6]
        if len(p) > 7:
            extra[(case, int(p[4]), m)] = p[7]
    else:
        case, n, val, u = p[2], p[3], p[4], p[5]
    try:
        x, n = float(val), int(n)
    except ValueError:
        continue
    v[(case, n)][m] = x; unit[case] = u
    if len(a) >= 3:
        try:
            s0 = [int(t) for t in a[1].split()]; s1 = [int(t) for t in a[2].split()]
            cnt[(case, n, m)] = [s1[i] - s0[i] for i in range(min(len(s0), len(s1)))]
        except ValueError:
            pass


def c(case, n, m):
    d = cnt.get((case, n, m))
    if not d:
        return "-"
    sps = "%.0f" % (d[0] / d[6]) if len(d) > 6 and d[6] else "-"
    return "%d / %d / %s" % (d[0], d[1], sps)


print("| case | N | off | A | B | A/off | B/off | **A/B** | A: delegated / handback / per session | B: same | check |")
print("|---|---|---|---|---|---|---|---|---|---|---|")
for key in sorted(v):
    case, n = key
    x = v[key]
    lower = unit.get(case) == "s"
    rr = lambda a, b: "%.2f" % ((b / a) if lower else (a / b)) if a and b else "-"
    chk = " ".join(sorted({extra[(case, n, m)] for m in ("off", "A", "B") if (case, n, m) in extra}))
    print("| %s | %d | %.4g | %.4g | %.4g | %s | %s | **%s** | %s | %s | %s |" % (
        case, n, x.get("off", 0), x.get("A", 0), x.get("B", 0), rr(x.get("A"), x.get("off")),
        rr(x.get("B"), x.get("off")), rr(x.get("A"), x.get("B")), c(case, n, "A"), c(case, n, "B"), chk))
