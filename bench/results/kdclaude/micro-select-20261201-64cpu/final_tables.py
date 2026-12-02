#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0
"""final_tables.py DATA_DIR [--no-f1]: the table of the reduced set (README
sections 11 and 12). A case's points come from the newest run that has
them: f1 (final_curves.sh: kdall45 and the final allow lists, three runs
per point), else rm1 (will-it-scale without address-space randomisation,
kdall44, three runs), else u3 (native, kd off) and u3c (kd on), one run.
Median of the runs, and the spread of kd on / native over the runs at 64
workers. Reads DATA_DIR/f1.txt, rm1.txt and u3-curves-screen.txt (screen.sh
lines). --no-f1: section 11's table. Markdown on stdout."""
import collections
import math
import os
import statistics
import sys

d = sys.argv[1]
NS = (1, 8, 16, 32, 64)
RULE = ["wis-dup1", "wisp-fallocate2", "wis-pthread_mutex4", "vms-mmap-xread-rand-mt",
        "vms-mremap-xread-rand-mt", "pbe-ctl", "api-pipe", "api-seek", "wisp-pwrite3"]
ADDED = ["wis-lock1", "wis-mmap1"]
EXTRA = ["wis-brk1", "wis-brk2"]
LOCK = {"wis-dup1": "fd table", "wisp-fallocate2": "quota", "wis-pthread_mutex4": "futex bucket",
        "vms-mmap-xread-rand-mt": "page cache", "vms-mremap-xread-rand-mt": "slab",
        "pbe-ctl": "epoll mutex", "api-pipe": "pipe mutex", "api-seek": "f_pos_lock",
        "wisp-pwrite3": "inode rwsem", "wis-lock1": "fd table", "wis-mmap1": "mmap lock",
        "wis-brk1": "mmap lock", "wis-brk2": "mmap lock"}


def load(path, tags):
    v = collections.defaultdict(list)
    if not os.path.exists(path):
        return v
    for line in open(path):
        f = line.split(" | ")[0].split()
        if len(f) < 6 or f[0] not in tags:
            continue
        mode = f[1]
        if f[0] == "u3c":
            mode = "on"
        try:
            v[(mode, f[2], int(f[3]))].append(float(f[4]))
        except ValueError:
            pass
    return v


f1 = {} if "--no-f1" in sys.argv else load(os.path.join(d, "f1.txt"), ("f1",))
rm = load(os.path.join(d, "rm1.txt"), ("rm1",))
u3 = load(os.path.join(d, "u3-curves-screen.txt"), ("u3", "u3c"))


def src(c):
    for s in (f1, rm):
        if any(k[1] == c and k[0] == "on" for k in s):
            return s
    return u3


def med(v):
    return statistics.median(v) if v else None


def row(c):
    s = src(c)
    on, off, spread = [], None, None
    for n in NS:
        a, b = med(s.get(("on", c, n), [])), med(s.get(("native", c, n), []))
        on.append(a / b if a and b else None)
    a, b = med(s.get(("off", c, 64), [])), med(s.get(("native", c, 64), []))
    off = a / b if a and b else None
    r = [x / med(s[("native", c, 64)]) for x in s.get(("on", c, 64), [])] if s.get(("native", c, 64)) else []
    if len(r) > 1:
        spread = (min(r), max(r))
    return on, off, spread, "f1" if s is f1 else "rm1" if s is rm else "u3/u3c"


f2 = lambda x: "%.2f" % x if x is not None else "-"
print("| case | lock | data | " + " | ".join(str(n) for n in NS) + " | kd off 64 | kd on 64, runs |")
print("|---|---|---|" + "---|" * len(NS) + "---|---|")
gm = collections.defaultdict(list)
for group, ids in (("rule", RULE), ("added", ADDED), ("extra", EXTRA)):
    for c in ids:
        on, off, sp, where = row(c)
        print("| %s%s | %s | %s | " % (c, "" if group == "rule" else " (%s)" % group, LOCK[c], where) +
              " | ".join(("**%s**" % f2(x) if n == 64 else f2(x)) for n, x in zip(NS, on)) +
              " | %s | %s |" % (f2(off), "%.2f-%.2f" % sp if sp else "-"))
        if group != "extra":
            keys = ("rule", "all") if group == "rule" else ("all",)
            for k in keys:
                for n, x in zip(NS, on):
                    if x:
                        gm[(k, n)].append(x)
                if off:
                    gm[(k, "off")].append(off)
g = lambda v: math.exp(sum(map(math.log, v)) / len(v)) if v else None
for k, name in (("rule", "geomean, the nine of the rule"), ("all", "geomean, with lock1 and mmap1")):
    print("| **%s** | | | " % name + " | ".join(f2(g(gm[(k, n)])) for n in NS) +
          " | %s | |" % f2(g(gm[(k, "off")])))
