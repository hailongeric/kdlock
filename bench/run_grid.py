#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0
"""Run the nano grid, alternating the backends at every point.

For each profile and worker count, the runs of all selected backends (Native,
kd, and with --backends also the original TCLock) follow each other, in an
order that rotates per round and point, so slow drift of the host affects
them alike. Every result line carries the identity needed to compare it: kernel
release and build, source commit, profile, workers, round, backend and, for
kd, the execution-class counter deltas. Start the translator daemon first;
it does not affect the native locks.

  run_grid.py --out grid.jsonl --rounds 1
  run_grid.py --profiles mutex_c01 rwsem_c16_w20 --workers 1 8 32 --rounds 3
  run_grid.py --backends native kd tclock --out grid3.jsonl   # TCLock bench build
"""

import argparse
import json
import os
import platform
import subprocess
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import run_nano  # noqa: E402

# name: (family, lines, write_pct, post[, layout])
PROFILES = {
    "spin_c01": ("spin", 1, 100, 64),
    "spin_c08": ("spin", 8, 100, 64),
    "mutex_c01": ("mutex", 1, 100, 256),
    "mutex_c16": ("mutex", 16, 100, 256),
    "rwsem_c01_w1": ("rwsem", 1, 1, 256),
    "rwsem_c01_w20": ("rwsem", 1, 20, 256),
    "rwsem_c16_w1": ("rwsem", 16, 1, 256),
    "rwsem_c16_w20": ("rwsem", 16, 20, 256),
    "rwlock_c01_w1": ("rwlock", 1, 1, 256),
    "rwlock_c01_w20": ("rwlock", 1, 20, 256),
    "rwlock_c16_w1": ("rwlock", 16, 1, 256),
    "rwlock_c16_w20": ("rwlock", 16, 20, 256),
    # 8 lines: the c01/c08 grid of the application round (appgrid-20261118).
    "mutex_c08": ("mutex", 8, 100, 256),
    "rwsem_c08_w1": ("rwsem", 8, 1, 256),
    "rwsem_c08_w20": ("rwsem", 8, 20, 256),
    "rwlock_c08_w1": ("rwlock", 8, 1, 256),
    "rwlock_c08_w20": ("rwlock", 8, 20, 256),
    # Writers only: the delegation path of the rw families without readers.
    "rwsem_c01_w100": ("rwsem", 1, 100, 256),
    "rwlock_c01_w100": ("rwlock", 1, 100, 256),
    # `current` inside the section; compare with spin_c01 / mutex_c01.
    "spin_c01_curr": ("spin_curr", 1, 100, 64),
    "spin_c01_curw": ("spin_curw", 1, 100, 64),
    "mutex_c01_curr": ("mutex_curr", 1, 100, 256),
    "mutex_c01_curw": ("mutex_curw", 1, 100, 256),
    # The plain path alone, and sections that are handed back.
    "spin_c01_raw": ("spin_raw", 1, 100, 64),
    # No work between the operations: the lock is saturated and the rate is
    # the handover time (as will-it-scale lock1 on files->file_lock).
    "spin_c01_sat": ("spin", 1, 100, 0),
    "spin_c01_raw_sat": ("spin_raw", 1, 100, 0),
    "spin_c01_hb": ("spin_hb", 1, 100, 64),
    "rwlock_c01_hb": ("rwlock_hb", 1, 100, 256),
    "rwsem_c01_hb": ("rwsem_hb", 1, 100, 256),
    "mutex_c01_hb": ("mix", 1, 100, 256),
}
# Linked lists walked node by node (KDB_LAYOUT_LIST): 2, 4 and 8 nodes
# (the user, 2026-11-24: at most 8), writers only for the rw families and
# once with 20% writes at 8 nodes. Every node is a dependent cache miss for
# a lock whose holder moves.
for _f, _post in (("spin", 64), ("mutex", 256)):
    for _n in (2, 4, 8):
        PROFILES["%s_l%02d" % (_f, _n)] = (_f, _n, 100, _post, "list")
for _f in ("rwlock", "rwsem"):
    for _n in (2, 4, 8):
        PROFILES["%s_l%02d_w100" % (_f, _n)] = (_f, _n, 100, 256, "list")
    PROFILES["%s_l08_w20" % _f] = (_f, 8, 20, 256, "list")
LIST = [p for p in PROFILES if len(PROFILES[p]) > 4 and PROFILES[p][4] == "list"]
# TCLock's rcuht hash table (KDB_LAYOUT_HT), as its run scripts use it: spin
# and mutex with writes only, the rw families with 1 % and 20 % writes, and
# writes only as well; no work between operations (upstream's thread loop
# only draws the random values).
for _f in ("spin", "mutex", "rwlock", "rwsem"):
    PROFILES["%s_ht_w100" % _f] = (_f, 1, 100, 0, "ht")
for _f in ("rwlock", "rwsem"):
    for _w in (20, 1):
        PROFILES["%s_ht_w%d" % (_f, _w)] = (_f, 1, _w, 0, "ht")
HT = [p for p in PROFILES if len(PROFILES[p]) > 4 and PROFILES[p][4] == "ht"]
# With a non-critical section (the user, 2026-11-27): the work between
# operations is long enough that the native lock scales up to about 4
# workers and then loses to contention (calibrated on kdnat24,
# bench/results/kdclaude/nano-ncs-20261127-60cpu/ncs_cal.sh). One post value
# per profile: about 1.4 ns per round on the 2.8 GHz host (512 rounds: 0.72 us).
NCS_POST = {("spin", 2, "list"): 640, ("spin", 4, "list"): 768, ("spin", 8, "list"): 1536,
            ("spin", 1, "ht"): 768, ("mutex", 2, "list"): 512, ("mutex", 8, "list"): 1536,
            ("mutex", 1, "ht"): 768, ("rwlock", 8, "list"): 1536, ("rwsem", 8, "list"): 1024,
            # two counters in blocks of their own (independent loads): Native
            # peaks at 4 workers with 512 rounds for every family (ncs2.sh)
            ("spin", 2, "array"): 512, ("mutex", 2, "array"): 512,
            ("rwlock", 2, "array"): 512, ("rwsem", 2, "array"): 512}
_LNAME = {"ht": lambda n: "ht", "list": lambda n: "l%02d" % n, "array": lambda n: "c%02d" % n}
for (_f, _n, _l), _post in NCS_POST.items():
    PROFILES["%s_%s_ncs" % (_f, _LNAME[_l](_n))] = (_f, _n, 100, _post, _l)
NCS = [p for p in PROFILES if p.endswith("_ncs")]
# The "classic" set (the user, 2026-11-30): Native should rise, peak, fall
# and settle lower across NUMA. Longer non-critical sections than *_ncs put
# Native's peak at 6-12 workers (nano-ncs-20261127-60cpu ncs3.sh s3); fixed
# lengths (random ones round the peak off). Workloads after the papers:
# shared cache lines updated in the section (CST, MutexBench-style: array
# of 2), TCLocks' rcuht hash table, and a dependent path as in CNA's AVL
# key-value map (list of 8).
CLASSIC_POST = {("spin", 2, "array"): 1150, ("spin", 1, "ht"): 1900, ("spin", 8, "list"): 1536,
                ("mutex", 2, "array"): 1700, ("mutex", 1, "ht"): 1900,
                ("rwlock", 2, "array"): 1150, ("rwsem", 2, "array"): 1150}
for (_f, _n, _l), _post in CLASSIC_POST.items():
    PROFILES["%s_%s_cls" % (_f, _LNAME[_l](_n))] = (_f, _n, 100, _post, _l)
CLASSIC = [p for p in PROFILES if p.endswith("_cls")]
# A file's lock list (KDB_LAYOUT_RANGES, the user's OFD-like workload of
# 2026-11-30): 16 fixed ranges, queries, an insertion and a removal per
# eight iterations, all under one exclusive lock; post 0 = back-to-back.
for _f, _posts in (("spin", (0, 512, 1024, 1536)), ("mutex", (0, 512, 1024, 1536)),
                   ("rwlock", (0, 1024, 1536)), ("rwsem", (0, 1024, 1536))):
    for _p in _posts:
        PROFILES["%s_rg_p%d" % (_f, _p)] = (_f, 1, 100, _p, "ranges")
RANGES = [p for p in PROFILES if "_rg_p" in p]
# The default grid; the other profiles are run on request.
C08 = ["mutex_c08", "rwsem_c08_w1", "rwsem_c08_w20", "rwlock_c08_w1", "rwlock_c08_w20"]
GRID = [p for p in PROFILES
        if not p.endswith(("_curr", "_curw", "_raw", "_hb", "_w100", "_sat")) and p not in C08]
# Cachelines 1 and 8 of every family (--profiles appgrid).
APPGRID = ["spin_c01", "spin_c08", "mutex_c01", "mutex_c08",
           "rwsem_c01_w1", "rwsem_c08_w1", "rwsem_c01_w20", "rwsem_c08_w20",
           "rwlock_c01_w1", "rwlock_c08_w1", "rwlock_c01_w20", "rwlock_c08_w20"]
# 1-8 one by one, then every fourth up to 64 (the user asked for this grid on
# 2026-11-15; rounds up to 9 had 40, 48, 56, 64 instead of every fourth).
WORKERS = [1, 2, 3, 4, 5, 6, 7, 8] + list(range(12, 65, 4))


def identity():
    src = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    try:
        commit = subprocess.run(["git", "-C", src, "rev-parse", "--short=12", "HEAD"],
                                capture_output=True, text=True, timeout=10).stdout.strip()
        dirty = subprocess.run(["git", "-C", src, "status", "--porcelain", "--", src],
                               capture_output=True, text=True, timeout=10).stdout.strip()
    except (OSError, subprocess.SubprocessError):
        commit, dirty = "", ""
    # A tree without .git (a synced copy) names its source through KD_COMMIT/KD_DIRTY.
    commit = commit or os.environ.get("KD_COMMIT", "")
    dirty = dirty or os.environ.get("KD_DIRTY", "")
    return {"kernel": platform.release(), "build": platform.version(),
            "commit": commit or "unknown", "dirty": bool(dirty)}


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--out", required=True, help="JSON lines file (appended)")
    ap.add_argument("--profiles", nargs="+", default=GRID,
                    choices=list(PROFILES) + ["appgrid", "list", "ht", "ncs", "classic", "ranges"])
    ap.add_argument("--workers", type=int, nargs="+", default=WORKERS)
    ap.add_argument("--rounds", type=int, default=1)
    ap.add_argument("--ms", type=int, default=2000)
    ap.add_argument("--warmup-ms", type=int, default=500)
    ap.add_argument("--dev", default="/dev/kdbench")
    ap.add_argument("--commit", help="source commit, when git cannot run here")
    ap.add_argument("--max-cpus", type=int, default=0,
                    help="more workers than this share these CPUs (worker i on CPU i %% max); "
                         "backends that need a CPU per task are skipped there: TCLock (its "
                         "spinlock takes the guest down, its blocking adapters refuse) and "
                         "ShflLock's mutex and rwsem (per-CPU queue nodes; RWAQM's waiters spin "
                         "with preemption off and starve a holder that shares their CPU)")
    ap.add_argument("--latency", action="store_true",
                    help="time every operation (run_nano.py --latency)")
    ap.add_argument("--backends", nargs="+", default=["native", "kd"],
                    choices=list(run_nano.BACKEND))
    args = ap.parse_args()
    if "appgrid" in args.profiles:
        args.profiles = [p for p in args.profiles if p != "appgrid"] + APPGRID
    if "list" in args.profiles:
        args.profiles = [p for p in args.profiles if p != "list"] + LIST
    if "ht" in args.profiles:
        args.profiles = [p for p in args.profiles if p != "ht"] + HT
    if "ncs" in args.profiles:
        args.profiles = [p for p in args.profiles if p != "ncs"] + NCS
    if "classic" in args.profiles:
        args.profiles = [p for p in args.profiles if p != "classic"] + CLASSIC
    if "ranges" in args.profiles:
        args.profiles = [p for p in args.profiles if p != "ranges"] + RANGES

    ident = identity()
    if args.commit:
        ident["commit"] = args.commit
    fd = os.open(args.dev, os.O_RDWR)
    bad = 0
    with open(args.out, "a") as out:
        for rnd in range(args.rounds):
            for name in args.profiles:
                family, lines, wpct, post = PROFILES[name][:4]
                layout = PROFILES[name][4] if len(PROFILES[name]) > 4 else "array"
                prand = bool(PROFILES[name][5].get("post_rand")) if len(PROFILES[name]) > 5 else False
                for n in args.workers:
                    k = (rnd + n) % len(args.backends)
                    order = args.backends[k:] + args.backends[:k]
                    cpus = n if not args.max_cpus or n <= args.max_cpus else args.max_cpus
                    for backend in order:
                        if cpus < n and (backend == "tclock" or
                                         (backend == "shfllock" and family in ("mutex", "rwsem"))):
                            continue
                        a = argparse.Namespace(family=family, backend=backend, lines=lines, cpus=cpus,
                                               write_pct=wpct, post=post, first_cpu=0,
                                               layout=layout, post_rand=prand,
                                               latency=args.latency)
                        run_nano.run_once(fd, a, n, args.warmup_ms)
                        before = run_nano.kd_stats() if backend == "kd" else {}
                        res = run_nano.run_once(fd, a, n, args.ms)
                        after = run_nano.kd_stats() if backend == "kd" else {}
                        res.update(ident, profile=name, family=family, lines=lines, layout=layout,
                                   write_pct=wpct, post=post, post_rand=prand, workers=n, cpus=cpus,
                                   round=rnd,
                                   backend=backend, ms=args.ms, time=time.time(),
                                   kd_delta={k: after[k] - before.get(k, 0)
                                             for k in after if k != "delegation"},
                                   delegation=after.get("delegation"))
                        out.write(json.dumps(res) + "\n")
                        out.flush()
                        bad += not res["ok"]
                        print("%-15s n%-2d %-6s %s %7.3f" % (name, n, backend,
                              "ok  " if res["ok"] else "FAIL", res["mops"]), flush=True)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
