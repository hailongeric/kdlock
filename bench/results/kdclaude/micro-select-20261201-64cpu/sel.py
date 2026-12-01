#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0
"""The micro-benchmark selection: native lock share per candidate and what
kd does at each threshold (README here).

  sel.py DATA_DIR [--native u1] [--kd u2] [--pn 64] [--min 20] [--ids SHARE]

DATA_DIR holds screen.txt (screen.sh lines) and prof/ (the flat profiles of
the native pass at PN workers). Lock share: the share of the profile's
samples in kernel lock acquisition code (the slow paths and spinning of
spinlock, rwlock, mutex and rwsem, as pass.py of the lkp round counts it).
The profile is 3 s of perf record -a at 499 Hz on all CPUs; samples come
only from busy CPUs, so the share is of busy time, and a task asleep on a
lock adds nothing to it. The CPU lock share is that share times the busy
fraction (capped at 1): the share of all CPU time of the machine spent
acquiring kernel locks; the thresholds use it. kvm_vcpu_is_preempted counts as lock time: the
optimistic spinning of mutex and rwsem (osq_lock, *_spin_on_owner) calls it
in every iteration of its wait loop in this guest. kd off and kd on: the kd tag at PN workers, over
the native value at PN workers (another kernel and boot: a screening).
Output: markdown on stdout.
"""
import argparse
import math
import os
import re

NATIVE_LOCK = re.compile(
    r"^((native_)?queued_spin_lock_slowpath|queued_(read|write)_lock_slowpath|osq_lock|"
    r"mutex_spin_on_owner|__mutex_lock.*|mutex_lock.*|rwsem_spin_on_owner|"
    r"rwsem_down_(read|write)_slowpath|rwsem_optimistic_spin|"
    r"_raw_spin_lock.*|_raw_read_lock.*|_raw_write_lock.*|__pv_queued_spin_lock_slowpath|"
    r"(__raw_callee_save___)?kvm_vcpu_is_preempted)$")
KIND = [("spinlock", re.compile(r"queued_spin_lock_slowpath|_raw_spin_lock")),
        ("rwlock", re.compile(r"queued_(read|write)_lock_slowpath|_raw_(read|write)_lock")),
        ("mutex/rwsem", re.compile(r"osq_lock|mutex|rwsem|vcpu_is_preempted"))]
SUITE = [("api-", "real API (api_stress)"), ("wis-", "will-it-scale, threads"),
         ("wisp-", "will-it-scale, processes"), ("sng-", "stress-ng"),
         ("vms-", "vm-scalability"), ("pbe-", "perf bench epoll"), ("pbf-", "perf bench futex"),
         ("pbms-", "perf bench sched"), ("hb-", "hackbench"), ("ub-", "UnixBench"),
         ("ebizzy", "ebizzy"), ("tlbflush", "tlbflush")]
C = "delegated handback hb_frontier hb_miss offered plain sessions hb_region done_in_region".split()

ap = argparse.ArgumentParser()
ap.add_argument("dir")
ap.add_argument("--native", default="u1")
ap.add_argument("--kd", default="u2")
ap.add_argument("--pn", type=int, default=64)
ap.add_argument("--min", type=float, default=20)
ap.add_argument("--lockwait", help="tag of a lockwait.bt pass (DATA_DIR/lockwait/TAG-native-ID.txt): "
                "its lock time share replaces the CPU lock share as the selection measure")
ap.add_argument("--ids", type=float, help="print only the IDs with a CPU lock share of at least this")
a = ap.parse_args()
SAMPLES = 3 * 499 * 64


def suite(cid):
    for p, s in SUITE:
        if cid.startswith(p):
            return s
    return "other"


nat, kd, cnt, order = {}, {}, {}, []
for line in open(os.path.join(a.dir, "screen.txt")):
    parts = line.rstrip("\n").split(" | ")
    f = parts[0].split()
    if len(f) < 6:
        continue
    try:
        v = float(f[4])
    except ValueError:
        v = 0.0
    cid, n = f[2], int(f[3])
    if f[0] == a.native and f[1] == "native":
        nat[(cid, n)] = v
        if cid not in order:
            order.append(cid)
    elif f[0] == a.kd and f[1] in ("off", "on"):
        kd[(cid, n, f[1])] = v
        if f[1] == "on" and len(parts) == 3:
            b, e = parts[1].split(), parts[2].split()
            if len(b) == len(C) and len(e) == len(C):
                cnt[(cid, n)] = {k: int(y) - int(x) for k, x, y in zip(C, b, e)}


def profile(cid):
    path = os.path.join(a.dir, "prof", "%s-native-%s.txt" % (a.native, cid))
    if not os.path.exists(path):
        return None
    lock, nsamp, top, kinds = 0.0, None, [], {k: 0.0 for k, _ in KIND}
    for l in open(path):
        m = re.match(r"# Samples: ([\d.]+)([KM]?)", l)
        if m:
            nsamp = float(m.group(1)) * {"": 1, "K": 1e3, "M": 1e6}[m.group(2)]
            continue
        m = re.match(r"\s*([\d.]+)%\s+\[[k.]\]\s+(\S+)", l)
        if m:
            pct, sym = float(m.group(1)), m.group(2)
            if NATIVE_LOCK.match(sym):
                lock += pct
                for k, r in KIND:
                    if r.search(sym):
                        kinds[k] += pct
                        break
            if len(top) < 3:
                top.append("%s %.0f%%" % (sym, pct))
    return lock, (nsamp / SAMPLES) if nsamp else None, ", ".join(top), kinds


def lockwait(cid):
    """Lock time share of a lockwait pass: (spinning CPU time from the perf
    profile's 499 Hz samples in lock code + time asleep in a lock wait) over
    (workers x elapsed); also its two parts and the busy fraction."""
    path = os.path.join(a.dir, "lockwait", "%s-native-%s.txt" % (a.lockwait, cid))
    if not os.path.exists(path):
        return None
    spin = allc = blocked = 0.0
    el = n = nsamp = None
    for l in open(path):
        m = re.match(r"perf # Samples: ([\d.]+)([KM]?)", l)
        if m:
            nsamp = float(m.group(1)) * {"": 1, "K": 1e3, "M": 1e6}[m.group(2)]
            continue
        m = re.match(r"perf\s+([\d.]+)%\s+\[[k.]\]\s+(\S+)", l)
        if m:
            if NATIVE_LOCK.match(m.group(2)) and nsamp:
                spin += float(m.group(1)) / 100 * nsamp
            continue
        m = re.match(r"@(all|blocked): (\d+)", l)
        if m:
            if m.group(1) == "all":
                allc = int(m.group(2))
            else:
                blocked = int(m.group(2)) / 1e9
            continue
        m = re.match(r"elapsed ([\d.]+) workers (\d+)", l)
        if m:
            el, n = float(m.group(1)), int(m.group(2))
    if not el or not n:
        return None
    cap = n * el
    return dict(share=100 * min((spin / 499 + blocked) / cap, 1.0), spin=100 * spin / 499 / cap,
                blocked=100 * blocked / cap, elapsed=el)


for line in open(os.path.join(a.dir, "screen.txt")):
    f = line.split(" | ")[0].split()
    if a.lockwait and len(f) >= 6 and f[0] == a.lockwait and f[1] == "native" and f[2] not in order:
        order.append(f[2])

rows = []
for cid in order:
    v16, vp = nat.get((cid, 16)), nat.get((cid, a.pn))
    p = profile(cid)
    off, on = kd.get((cid, a.pn, "off")), kd.get((cid, a.pn, "on"))
    share = p[0] if p and vp else None
    cpu = share * min(p[1] or 0.0, 1.0) if share is not None else None
    lw = lockwait(cid) if a.lockwait else None
    if a.lockwait:
        cpu = lw["share"] if lw else None
    rows.append(dict(id=cid, suite=suite(cid), v16=v16, vp=vp, share=share, cpu=cpu, lw=lw,
                     busy=p[1] if p else None, top=p[2] if p else "-",
                     kind=max(p[3], key=p[3].get) if p and p[0] >= 1 else "-",
                     off=off / vp if off and vp else None, on=on / vp if on and vp else None,
                     onoff=on / off if on and off else None, k=cnt.get((cid, a.pn), {})))

if a.ids is not None:
    print("\n".join(x["id"] for x in rows if x["cpu"] is not None and x["cpu"] >= a.ids))
    raise SystemExit
f2 = lambda x: "%.2f" % x if x is not None else "-"
g = lambda x: "%.4g" % x if x else "-"
print("## Pool (%s, native at 16 and %d workers)\n" % (a.native, a.pn))
print("| suite | points | with a value at %d | %s >= 20%% | >= 50%% | >= 80%% |" % (a.pn, "lock time share" if a.lockwait else "CPU lock share"))
print("|---|---|---|---|---|---|")
for s in [s for _, s in SUITE]:
    r = [x for x in rows if x["suite"] == s]
    if not r:
        continue
    sh = [x["cpu"] for x in r if x["cpu"] is not None]
    print("| %s | %d | %d | %d | %d | %d |" % (s, len(r), sum(1 for x in r if x["vp"]),
          sum(v >= 20 for v in sh), sum(v >= 50 for v in sh), sum(v >= 80 for v in sh)))
print("| all | %d | %d | %d | %d | %d |\n" % (
    len(rows), sum(1 for x in rows if x["vp"]),
    *[sum(1 for x in rows if x["cpu"] is not None and x["cpu"] >= t) for t in (20, 50, 80)]))

M = "lock time share" if a.lockwait else "CPU lock share"
key = "cpu" if a.lockwait else "share"
cand = sorted([x for x in rows if x[key] is not None and x[key] >= a.min], key=lambda x: -(x["cpu"] or 0))
pc = lambda v: "%.0f%%" % v if v is not None else "-"
print("## Candidates: %s >= %.0f%% at %d workers (%d), by %s\n" % (
    M if a.lockwait else "lock share of busy time", a.min, a.pn, len(cand), M))
print("| candidate | suite | %s | spinning | asleep | u1 CPU lock share | u1 of busy time | lock | busy | native 16 | native %d | %d/16 | off/native | on/native | on/off | delegated | handbacks | hb_region | done_in_region | top symbols |" % (M, a.pn, a.pn))
print("|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|")
for x in cand:
    k = x["k"]
    lw = x["lw"] or {}
    u1cpu = x["share"] * min(x["busy"] or 0.0, 1.0) if x["share"] is not None else None
    print("| %s | %s | %s | %s | %s | %s | %s | %s | %s | %s | %s | %s | %s | %s | %s | %s | %s | %s | %s | %s |" % (
        x["id"], x["suite"], pc(x["cpu"]), pc(lw.get("spin")), pc(lw.get("blocked")), pc(u1cpu), pc(x["share"]),
        x["kind"], "%.0f%%" % (100 * x["busy"]) if x["busy"] else "-",
        g(x["v16"]), g(x["vp"]), f2(x["vp"] / x["v16"]) if x["v16"] and x["vp"] else "-",
        f2(x["off"]), f2(x["on"]), f2(x["onoff"]), k.get("delegated", "-"), k.get("handback", "-"),
        k.get("hb_region", "-"), k.get("done_in_region", "-"), x["top"]))

print("\n## Thresholds: kd on over native at %d workers for the cases at or above each %s\n" % (a.pn, M))
print("| %s >= | cases | with kd data | on/native >= 1.1 | 0.95-1.1 | < 0.95 | geomean | median |" % M)
print("|---|---|---|---|---|---|---|---|")
for t in (20, 30, 40, 50, 60, 70, 80, 90):
    s = [x for x in rows if x["cpu"] is not None and x["cpu"] >= t]
    v = sorted(x["on"] for x in s if x["on"])
    if not s:
        continue
    gm = math.exp(sum(math.log(y) for y in v) / len(v)) if v else None
    print("| %d%% | %d | %d | %d | %d | %d | %s | %s |" % (
        t, len(s), len(v), sum(y >= 1.1 for y in v), sum(0.95 <= y < 1.1 for y in v),
        sum(y < 0.95 for y in v), f2(gm), f2(v[len(v) // 2]) if v else "-"))
