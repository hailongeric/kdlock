#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0
"""metis_tables.py DIR KD_TAG NATIVE_TAG: the tables of the Metis study.

DIR/KD_TAG/summary.txt (metis_kd.sh) and DIR/NATIVE_TAG/summary.txt
(metis_native.sh): wall time per step and worker count, kd's counters per
run, learning convergence. DIR/KD_TAG/kdd.log (the daemon, -v): per site
the misses, the handbacks with their exit kinds, switch-offs and denials;
site and code addresses are named from DIR/KD_TAG/sites.txt when present
("ADDR NAME" lines, symsites.py). Markdown on stdout.
"""
import collections
import os
import re
import sys

d, kt, nt = sys.argv[1], sys.argv[2], sys.argv[3]
KIND = {1: "unlock", 2: "sleeping acquire", 3: "miss code", 4: "miss indirect", 5: "miss return",
        6: "frontier", 7: "budget", 8: "unlock ancestor", 9: "nested spin acquire"}
OP = {1: "pinned", 2: "user"}


def runs(path):
    out = []
    if not os.path.exists(path):
        return out
    for l in open(path):
        head, _, tail = l.rstrip("\n").partition(" | ")
        f = head.split()
        if len(f) >= 4 and f[1] not in ("start", "pcpu", "done"):
            k = tail.split()
            c = {k[i]: int(k[i + 1]) for i in range(0, len(k) - 1, 2)}
            try:
                t = float(f[3]) if f[1] != "native" else float(f[4])
            except ValueError:
                t = None
            try:
                step, n = (f[1], int(f[2])) if f[1] != "native" else (f[2], int(f[3]))
            except (ValueError, IndexError):
                continue
            m = re.search(r"daemon_ticks (\d+)", head)
            if m:
                c["daemon_ticks"] = int(m.group(1))
            out.append((step, n, t, c))
    return out


kd = runs(os.path.join(d, kt, "summary.txt"))
nat = runs(os.path.join(d, nt, "summary.txt"))
T = collections.defaultdict(list)
for step, n, t, c in kd + nat:
    if t is not None:
        T[(step, n)].append(t)
mean = lambda v: sum(v) / len(v) if v else None
f2 = lambda x: "%.2f" % x if x is not None else "-"
ns = [1, 8, 16, 32, 48, 64]
print("## Wall time (s), mean of the runs (native: %s, kd: %s)\n" % (nt, kt))
print("| N | native | kd off | kd on | off/native speed | on/native speed | on/off speed |")
print("|---|---|---|---|---|---|---|")
for n in ns:
    a, b, c = mean(T[("time", n)]), mean(T[("off", n)]), mean(T[("on", n)])
    sp = lambda x, y: "%.2f" % (x / y) if x and y else "-"
    print("| %d | %s | %s | %s | %s | %s | %s |" % (n, f2(a), f2(b), f2(c), sp(a, b), sp(a, c), sp(b, c)))

KEYS = ["delegated", "sessions", "handback", "hb_miss", "hb_frontier", "hb_user", "hb_pinned",
        "hb_acquire", "hb_downgrade", "hb_other", "offered", "plain", "head_sleep", "parked",
        "wr_steal", "wr_handoff", "era_gate", "era_claim", "stop_plain", "stop_resched",
        "stop_handoff", "stop_ctx", "stop_budget", "stop_era", "numa_deferred", "mode_enter",
        "mode_exit", "site_retry", "vdown", "vdown_hb", "hb_region", "done_in_region", "pcpu_repair",
        "abandon", "no_spin", "rd_behind", "rd_queue"]
print("\n## kd counters per run (kd on and learning; sums over the runs of a step and N)\n")
S = collections.OrderedDict()
for step, n, t, c in kd:
    if step in ("on", "learn", "sample", "discover"):
        a = S.setdefault((step, n), collections.Counter())
        a.update(c)
        a["runs"] += 1
cols = [k for k in KEYS if any(v.get(k) for v in S.values())]
print("| step | N | runs | " + " | ".join(cols) + " |")
print("|---|---|---|" + "---|" * len(cols))
for (step, n), v in S.items():
    print("| %s | %d | %d | " % (step, n, v["runs"]) + " | ".join(str(v.get(k, 0)) for k in cols) + " |")

print("\n## Learning, run by run (64 and 32 workers)\n")
print("| run | N | s | delegated | handback | hb_miss | hb_frontier | offered | plain |")
print("|---|---|---|---|---|---|---|---|---|")
i = 0
for step, n, t, c in kd:
    if step == "learn":
        i += 1
        print("| %d | %d | %s | %d | %d | %d | %d | %d | %d |" % (
            i, n, f2(t), c.get("delegated", 0), c.get("handback", 0), c.get("hb_miss", 0),
            c.get("hb_frontier", 0), c.get("offered", 0), c.get("plain", 0)))

names = {}
p = os.path.join(d, kt, "sites.txt")
if os.path.exists(p):
    for l in open(p):
        f = l.split()
        if len(f) >= 2:
            names[int(f[0], 16)] = f[1]
nm = lambda a: names.get(int(a, 16), a)
log = os.path.join(d, kt, "kdd.log")
if not os.path.exists(log):
    sys.exit()
site = collections.defaultdict(lambda: collections.Counter())
where = collections.defaultdict(lambda: collections.Counter())
den = collections.defaultdict(list)
insns = {}
for l in open(log):
    m = re.match(r"site (0x[0-9a-f]+): miss (\w+) at (\S+) -> (\S+)", l)
    if m:
        site[m.group(1)]["miss " + m.group(2)] += 1
        where[m.group(1)]["miss %s at %s -> %s" % (m.group(2), m.group(3), m.group(4))] += 1
        continue
    m = re.match(r"site (0x[0-9a-f]+): handback (?:with a region open )?at (\S+), exit (0x[0-9a-f]+)", l)
    if m:
        x = int(m.group(3), 16)
        k = KIND.get(x & 0xff, str(x & 0xff))
        op = OP.get((x >> 8) & 0xff) if (x & 0xff) == 6 else None
        lab = "handback %s%s" % (k, " (%s)" % op if op else "")
        site[m.group(1)][lab] += 1
        where[m.group(1)]["%s at %s" % (lab, m.group(2))] += 1
        continue
    m = re.match(r"site (0x[0-9a-f]+): completed inside a region at (\S+)", l)
    if m:
        site[m.group(1)]["completed in region"] += 1
        continue
    m = re.match(r"site (0x[0-9a-f]+) switched off by the kernel \((\d+) handed back; (.*)\)", l)
    if m:
        site[m.group(1)]["switched off"] += 1
        continue
    m = re.match(r"site (0x[0-9a-f]+) \((\S+)\): denied: (.*)", l)
    if m:
        site[m.group(1)]["denied"] += 1
        den[m.group(1)].append(m.group(3).strip())
        names.setdefault(int(m.group(1), 16), m.group(2))
        continue
    m = re.match(r"site (0x[0-9a-f]+): (\d+) instructions,", l)
    if m:
        site[m.group(1)]["published"] += 1
        insns[m.group(1)] = int(m.group(2))
print("\n## Daemon log (%s/kdd.log): per site\n" % kt)
print("| site | instructions (last image) | published | events |")
print("|---|---|---|---|")
for s, c in sorted(site.items(), key=lambda kv: -sum(kv[1].values())):
    ev = ", ".join("%s %d" % (k, v) for k, v in c.most_common() if k != "published")
    print("| %s | %s | %d | %s |" % (nm(s), insns.get(s, "-"), c.get("published", 0), ev))
print("\n## Daemon log: where, per site (most frequent first, up to 12 each)\n")
for s, c in sorted(where.items(), key=lambda kv: -sum(kv[1].values())):
    print("* **%s** (%s)" % (nm(s), s))
    for k, v in c.most_common(12):
        print("  * %d x %s" % (v, k))
    for why in den.get(s, [])[:3]:
        print("  * denied: %s" % why)
