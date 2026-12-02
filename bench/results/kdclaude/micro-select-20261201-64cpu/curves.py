#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0
"""curves.py DATA_DIR [--tag u3] [--ids FILE]: the curves of the selected
micro benchmarks (README section 5): native (kdnat26), kd off and kd on
(kdall44) at each worker count, from DATA_DIR/screen.txt (screen.sh lines;
no profile in any of them, the same order of points in every mode).

Tables (markdown on stdout): per case the native rate and kd off and kd on
over native at every worker count, with the sections delegated and handed
back at the largest count; per suite the geometric means; the checks
(handbacks, hb_region, done_in_region) summed over the kd-on points.
--ids: only the cases listed in FILE (one ID per line).
"""
import argparse
import collections
import math
import os

SUITE = [("api-", "real API"), ("wis-", "will-it-scale, threads"), ("wisp-", "will-it-scale, processes"),
         ("sng-", "stress-ng"), ("vms-", "vm-scalability"), ("pbe-", "perf bench epoll"),
         ("pbf-", "perf bench futex"), ("pbms-", "perf bench sched"), ("hb-", "hackbench"),
         ("ub-", "UnixBench"), ("ebizzy", "ebizzy"), ("tlbflush", "tlbflush")]
C = "delegated handback hb_frontier hb_miss offered plain sessions hb_region done_in_region".split()
ap = argparse.ArgumentParser()
ap.add_argument("dir")
ap.add_argument("--tag", default="u3")
ap.add_argument("--on-tag", help="tag of the kd-on points, if not --tag (u3c: the rerun of README section 8)")
ap.add_argument("--ids")
a = ap.parse_args()
want = set(open(a.ids).read().split()) if a.ids else None


def suite(cid):
    for p, s in SUITE:
        if cid.startswith(p):
            return s
    return "other"


V, K, order, ns = {}, {}, [], set()
for line in open(os.path.join(a.dir, "screen.txt")):
    parts = line.rstrip("\n").split(" | ")
    f = parts[0].split()
    if len(f) < 6 or f[1] not in ("native", "off", "on"):
        continue
    if f[0] != (a.on_tag or a.tag if f[1] == "on" else a.tag):
        continue
    cid, n = f[2], int(f[3])
    if want is not None and cid not in want:
        continue
    try:
        v = float(f[4])
    except ValueError:
        v = 0.0
    V[(cid, n, f[1])] = v
    ns.add(n)
    if cid not in order:
        order.append(cid)
    if f[1] == "on" and len(parts) == 3:
        b, e = parts[1].split(), parts[2].split()
        if len(b) == len(C) and len(e) == len(C):
            K[(cid, n)] = {k: int(y) - int(x) for k, x, y in zip(C, b, e)}
ns = sorted(ns)
top = ns[-1]
r = lambda x, y: x / y if x and y else None
f2 = lambda x: "%.2f" % x if x is not None else "-"
gm = lambda v: math.exp(sum(math.log(x) for x in v) / len(v)) if v else None

print("## Per case: native rate, kd off / native, kd on / native (%s)\n" % a.tag)
print("| case | suite | " + " | ".join("native %d" % n for n in ns) + " | " +
      " | ".join("off/nat %d" % n for n in ns) + " | " + " | ".join("on/nat %d" % n for n in ns) +
      " | delegated %d | handed back %d |" % (top, top))
print("|---|---|" + "---|" * (3 * len(ns) + 2))
for cid in order:
    nat = [V.get((cid, n, "native")) for n in ns]
    off = [r(V.get((cid, n, "off")), V.get((cid, n, "native"))) for n in ns]
    on = [r(V.get((cid, n, "on")), V.get((cid, n, "native"))) for n in ns]
    k = K.get((cid, top), {})
    print("| %s | %s | " % (cid, suite(cid)) + " | ".join("%.4g" % x if x else "-" for x in nat) + " | " +
          " | ".join(f2(x) for x in off) + " | " + " | ".join(f2(x) for x in on) +
          " | %s | %s |" % (k.get("delegated", "-"), k.get("handback", "-")))

print("\n## Per suite: geometric means of kd on / native (and kd off / native)\n")
print("| suite | cases | " + " | ".join("%d" % n for n in ns) + " | on >= 1.1x at %d | on < 0.95x at %d |" % (top, top))
print("|---|---|" + "---|" * (len(ns) + 2))
by = collections.OrderedDict()
for cid in order:
    by.setdefault(suite(cid), []).append(cid)
by["all"] = list(order)
for s, ids in by.items():
    cells = []
    for n in ns:
        on = [r(V.get((c, n, "on")), V.get((c, n, "native"))) for c in ids]
        off = [r(V.get((c, n, "off")), V.get((c, n, "native"))) for c in ids]
        on = [x for x in on if x]
        off = [x for x in off if x]
        cells.append("%s (%s)" % (f2(gm(on)), f2(gm(off))))
    t = [r(V.get((c, top, "on")), V.get((c, top, "native"))) for c in ids]
    t = [x for x in t if x]
    print("| %s | %d | " % (s, len(ids)) + " | ".join(cells) +
          " | %d | %d |" % (sum(x >= 1.1 for x in t), sum(x < 0.95 for x in t)))

tot = collections.Counter()
for k in K.values():
    tot.update(k)
print("\nkd on, all points: delegated %d, handed back %d, hb_region %d, done_in_region %d" % (
    tot["delegated"], tot["handback"], tot["hb_region"], tot["done_in_region"]))
