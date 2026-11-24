# Why delegating the mmap lock did not pay across nodes, and the fix (2026-11-24)

The user asked why delegation gains nothing, or loses, once the workers of
will-it-scale mmap1 and mmap2 span both NUMA nodes (48-60 workers: 0.84-0.95
of kd off, `../trend-20261124-60cpu/`), and to combine the rwsem eras with
delegation. kdclaude VM, 64 vCPUs as 2 nodes of 32, host A at 2.8 GHz.

## Method

* **The same 32 threads on one node or on two**: will-it-scale's `-n` sets
  the placement. `-t 32 -n 32` puts the threads on CPUs 0-31 (node 0,
  "1x32"), `-t 32 -n 64` on 0-15 and 32-47 ("2x16"); `-t 60 -n 32` uses
  CPUs 0-59 ("60").
* **A profiler that does not change what it measures**
  (`bench/vm/ksample.c`). `perf record` registers side-band events, and while
  one exists every `mmap`, `munmap` and `brk` calls `perf_event_mmap()` ->
  `perf_iterate_sb()`; the copy hands that back (perf per-CPU state is
  denied), the sites switch off and the profile shows plain mode. ksample
  samples cycles per CPU with the IP only. `ksample_report.py` attributes
  addresses in images to the source instruction they copy
  (`kd_daemon.py --image-map`).
* **RCU grace-period latency** (`bench/vm/rcu_lat.c`): `membarrier(GLOBAL)`
  waits for `synchronize_rcu()`; timed from CPU 63, which no worker uses.
* Each point runs 14 s; from 5 to 9 s the profile or the latency is taken
  and the kd counters are read around it.
* Two pitfalls found on the way, now fixed: scripts that started the daemon
  as `(cd jit && setsid nohup ... &)` recorded the wrong PID and never
  stopped it (nm1 and nm2 here ran with daemons left over: nm2's "off" was
  delegated, nm1's profiles mixed images; fixed in every script, commit
  40b08fa8). And images stay published after a daemon exits
  (`bench/vm/kd_drop_sites.py`).

## Findings

**1. kd off gets faster across nodes, delegation slower** (nm3, kdall40, two
runs per point, ops/s):

| | kd off | kd on | on/off |
|---|---|---|---|
| mmap1 1x32 | 305 k / 280 k | 378 k / 380 k | 1.30 |
| mmap1 2x16 | 362 k / 360 k | 333 k / 344 k | 0.94 |
| mmap1 60 | 337 k / 337 k | 307 k / 310 k | 0.91 |
| mmap2 1x32 | 353 k / 352 k | 376 k / 370 k | 1.06 |
| mmap2 2x16 | 385 k / 391 k | 352 k / 350 k | 0.90 |
| mmap2 60 | 366 k / 367 k | 305 k / 311 k | 0.84 |

kd off across nodes runs in eras: the other node's threads wait for their
era (`era_gate` 65 k per 4 s, the era changes about every millisecond), so
16 threads contend at a time. With delegation the eras are gone (`era_gate`
0-1 000); the sessions alternate the nodes by NUMA order instead
(`numa_deferred` 11-17 k per 4 s).

**2. The loss is in the copies, not in the session code** (nm3 profiles):
the combiner path is about 92 % busy in every placement, and per delegated
section mmap1's copy took 1.01-1.04 us on one node, 1.15-1.16 us as 2x16 and
1.26-1.28 us at 60, while the session code stayed at 0.19-0.24 us. Not the
page allocator: page allocations and frees per 4 s were the same with and
without delegation, `numa_miss` 0, and inside the copies the page allocator
took about 0.5 % and slab 9-12 % of the time.

**3. Longer sessions make it worse across nodes, better on one** (nm4,
`batch_mm.sh`, kd_batch):

| ops/s (2 runs) | 1024 | 4096 (default) | 16384 | 65536 |
|---|---|---|---|---|
| mmap1 1x32 | 365 k / 367 k | 378 k / 377 k | 395 k / 388 k | 402 k / 408 k |
| mmap1 2x16 | 362 k / 361 k | 350 k / 345 k | 321 k / 318 k | 330 k / 320 k |
| copy per section, 2x16 | 1.10-1.12 us | 1.15-1.21 us | 1.26-1.29 us | 1.30-1.31 us |

So the cost accumulates within a session; it is not paid once per switch.

**4. RCU grace periods** (nm5, `rcu_mm.sh`; idle: 8 ms):

| mmap1, 32 threads | ops/s | grace period (median) | maple nodes allocated |
|---|---|---|---|
| kd off 1x32 | 291-305 k | 180 ms | 130-160 k |
| **kd off 2x16 (eras)** | **359-364 k** | **12-13 ms** | **about 20 k** |
| kd on 1x32, kd_batch 1024 / 4096 / 16384 | 366 / 382 / 391 k | 170-210 ms | 120-250 k |
| kd on 2x16, kd_batch 1024 | 367-371 k | 58-63 ms | 23-75 k |
| kd on 2x16, kd_batch 4096 | 349-352 k | 165-182 ms | 100-190 k |
| kd on 2x16, kd_batch 16384 | 332-334 k | 209-210 ms | 70-130 k |

A CPU that spins with preemption disabled reports no RCU quiescent state.
kd's waiters spin that way in the queue, plain or delegated, so with 30 CPUs
spinning nearly all the time the grace periods stretch to about 200 ms.
The era waiters of kd off wait with preemption enabled, so RCU passes: 12
ms, and munmap's maple tree nodes, freed through RCU, are returned within
the working set (about 20 k allocated against 100-250 k).

**Mechanism.** Across nodes, delegation lost the eras: a queue head starts
an era from its measurements when it takes the lock, which in delegation is
once per session of thousands of sections, and the era runs out after one
or two ticks (HZ 1000), long before the session ends. The other node's
writers find no era, queue, and are passed over by NUMA order; they spin
with preemption off for the rest of the session. The grace periods stretch
with the session, the RCU-freed tree nodes pile up, and the copies' work
runs over colder memory: the per-section cost grows with the session
length, and at 4096 the copy is 13-24 % slower than on one node. On one node
the same long grace periods cost delegation little (1.0 us per section at
every session length); why that differs is not measured (the freed memory
stays on one socket's caches, presumably).

## The fix (kdall41): delegated sessions keep their node's era

A combining session of an rwsem renews its node's era every 64 sections
(`kd_family.session_tick`, `kd_rw_era_session()`; at most one store per tick)
and ends when another node has taken the era over after its bound. The
other node's writers wait at the era gate with preemption enabled, as in kd
off, and get the lock when their era begins. Switch:
`kd_rw_era_session` (core param, default 1).

**A/B in one boot** (ea1, `era_ab.sh`, kdall41, the switch flipped between
runs, one daemon, two rounds):

| ops/s | kd off | sessions without (0) | **with (1)** | 1/0 | 1/off |
|---|---|---|---|---|---|
| mmap1 1x32 | 295 k | 382 k / 383 k | 382 k / 382 k | 1.00 | 1.29 |
| mmap1 2x16 | 367 k | 353 k / 352 k | **399 k / 403 k** | **1.14** | **1.09** |
| mmap1 60 | 338 k | 307 k / 307 k | **369 k / 373 k** | **1.21** | **1.10** |
| mmap2 1x32 | 357 k | 376 k / 376 k | 378 k / 372 k | 1.00 | 1.05 |
| mmap2 2x16 | 387 k | 359 k / 355 k | **395 k / 393 k** | **1.10** | 1.02 |
| mmap2 60 | 368 k | 305 k / 307 k | **375 k / 375 k** | **1.22** | 1.02 |

* Across nodes the grace periods are back to 10-12 ms (150-210 ms without),
  the other node's writers wait at the gate (`era_gate` 64-120 k per 4 s),
  and the sessions end at the era change (`stop_era` 900-1 900 per 4 s,
  about 600 sections each).
* Fairer: least over most operations per thread at 60 threads 0.96, against
  0.30 without (kd off: 0.95) (`data/ea1-minmax.txt`).
* One node: unchanged.

**On the other rwsem users** (ea2, `era_apps.sh`, kdall41, one boot: kd off,
three learning passes, then `kd_rw_era_session` 1, 0, 1, 0; one run per point
and pass; `data/ea2-runs.txt`). Ratio 1/0 of the two runs' means:

| case | 8 | 16 | 32 | 48 | 60 |
|---|---|---|---|---|---|
| mmap1 | 1.00 | 1.00 | 1.00 | **1.17** | **1.19** |
| mmap2 | 1.00 | 1.00 | 1.00 | **1.18** | **1.21** |
| brk1 | 0.96 | 1.05 | 0.98 | **1.18** | **1.18** |
| MRDM | 0.98 | 0.99 | 1.00 | 1.00 | 0.99 |
| LevelDB | 1.03 | 1.01 | 1.01 | 1.04 | 0.98 |
| Apache (single) | 0.99 | 0.99 | 1.01 | 1.01 | 0.95 |
| fio | 0.91 | 1.01 | 1.01 | 0.90 | 0.83 |

Over kd off, with the switch on: mmap1 1.10-1.23, mmap2 1.02-1.21, brk1
1.14-1.59, MRDM 0.98-1.42. The switch acts only in delegated sessions of 64
sections or more: fio delegates nothing (its `delegated` count does not move)
and Apache's sessions are 5-8 sections, so their differences are run-to-run
variation of single runs (fio was 0.70 at one point of an earlier pass);
fio's lower values at 48 and 60 in both rounds are left to be confirmed.
kdall41 correctness checks clean (`data/ea2-steps-and-k41.txt`: run_corr
plain and delegated 246 points each, 0 failed; locktorture, test-ww_mutex,
mm_stress; no kernel complaint).

## Files

| file | content |
|---|---|
| `numa_mm.sh` | placements x kd off/on with ksample profiles (nm1-nm3) |
| `batch_mm.sh` | session lengths (nm4) |
| `rcu_mm.sh` | grace-period latency (nm5) |
| `era_ab.sh` | the fix, A/B in one boot (ea1) |
| `era_apps.sh`, `data/ea2-runs.txt`, `data/ea2-steps-and-k41.txt` | the fix on the other rwsem users (ea2), kdall41 checks |
| `data/nm3-summary.txt`, `data/nm3-reports/` | placements, counters, profiles (clean) |
| `data/nm4-*`, `data/nm5-summary.txt` | session lengths, grace periods |
| `data/ea1-summary.txt`, `data/ea1-minmax.txt` | the A/B |
| `data/nm1-summary.txt` | the first run (a learning daemon still running in its kd-on part) |
