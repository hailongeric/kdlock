# Nano with a non-critical section (2026-11-27, kdnat24, 60 CPUs)

The user (2026-11-27): the nano cases had no non-critical section, so every
lock was fastest on one CPU. With work between the operations, throughput
should grow with the CPUs, peak near 4 of them, and then fall to lock
contention.

## Setup

* Kernel `kdnat24`: the native twin of kdall43 (the same kd source,
  `CONFIG_KDLOCK_ALL` off, stats on; output directory `outnat3`). The bench
  module with the TCLock backend (`bench/vm/tcbuild.sh`; TCLock and
  ShflLock from `tclock_backend`, NUMA order on). Host A at 2.8 GHz.
* The non-critical section is `run_nano.py --post`: register-only rounds
  after each unlock (a dependent multiply-add per round, about 1.4 ns; 512
  rounds take 0.72 us). Up to now the nano profiles ran with 64 (spin) or
  256 rounds (0.09 / 0.36 us) and 0 for the hash table.
* Critical sections as before: a linked list of 2, 4 or 8 nodes walked and
  incremented node by node (each node a dependent miss when the holder
  moves), or TCLock's rcuht hash table; rwlock and rwsem writers only.

## Calibration (`ncs_cal.sh` c1, `c1.jsonl`): Native at 1-16 workers

With 0 rounds every profile is fastest at 1 worker and loses 5-50x at 2.
With rounds, Native scales until the lock saturates; the value per profile
puts that near 4 workers (Mops/s, Native):

| profile | post | 1 | 2 | 3 | 4 | 6 | 8 | 16 |
|---|---|---|---|---|---|---|---|---|
| mutex, list of 2 | 0 | 50.2 | 9.7 | 9.8 | 9.9 | 9.8 | 10.1 | 10.0 |
| mutex, list of 2 | 512 | 1.36 | 2.71 | 4.06 | **5.14** | 3.36 | 3.26 | 3.29 |
| spin, list of 8 | 0 | 73.0 | 1.59 | 1.58 | 1.59 | 1.54 | 1.54 | 1.59 |
| spin, list of 8 | 1024 | 0.68 | 1.06 | **1.62** | 1.37 | 1.47 | 1.43 | 1.48 |

Chosen (`run_grid.py`, `NCS_POST`, profiles `*_ncs`): spin lists of 2 / 4 /
8 nodes 640 / 768 / 1536 rounds, spin hash table 768, mutex lists of 2 / 8
512 / 1536, mutex hash table 768, rwlock list of 8 1536, rwsem list of 8
1024.

## Grid (`ncs_grid.sh` g1, `g1.jsonl`)

Native, kd, TCLock (and ShflLock for the spin profiles) alternating at every
point, 1 2 3 4 6 8 16 32 48 60 workers (worker i on CPU i; CPUs 0-29 one
node, 30-59 the other), 2 s per run after 0.5 s warm-up, one round; the
daemon delegates the bench module only. Every data oracle passed (310 runs),
no handback, no kernel complaint, per-CPU lock bytes 0 of 64 before and
after. Mops/s; "deleg" is kd's share of operations that ran delegated.

| profile | backend | 1 | 2 | 3 | 4 | 6 | 8 | 16 | 32 | 48 | 60 |
|---|---|---|---|---|---|---|---|---|---|---|---|
| spin, list of 2 | Native | 1.08 | 2.16 | 3.25 | **4.33** | 3.82 | 4.28 | 4.42 | 4.36 | 2.45 | 2.38 |
| | kd | 1.08 | 2.17 | 3.25 | 4.33 | 3.97 | 4.35 | 7.77 | **9.85** | 9.59 | 9.50 |
| | TCLock | 1.08 | 2.17 | 3.25 | 4.24 | 3.01 | 3.14 | 3.86 | 3.79 | 3.85 | 3.83 |
| | ShflLock | 1.08 | 2.17 | 3.25 | 4.32 | 3.93 | 4.13 | 4.09 | 3.70 | 2.20 | 2.10 |
| | deleg | 0 | 0 | 0 | 0 | 0 | 0 | 98 % | 99 % | 100 % | 100 % |
| spin, list of 4 | Native | 0.90 | 1.63 | 2.42 | **2.47** | 2.54 | 2.57 | 2.63 | 2.52 | 1.72 | 1.61 |
| | kd | 0.90 | 1.63 | 2.39 | 2.70 | 2.65 | 2.60 | 6.55 | 7.33 | **7.69** | 7.33 |
| | TCLock | 0.90 | 1.62 | 2.42 | 2.41 | 2.33 | 2.80 | 3.57 | 3.74 | 3.72 | 3.77 |
| | ShflLock | 0.90 | 1.62 | 2.48 | 2.60 | 2.54 | 2.51 | 2.36 | 2.30 | 1.96 | 1.95 |
| spin, list of 8 | Native | 0.45 | 0.77 | 1.14 | **1.54** | 1.59 | 1.43 | 1.41 | 1.53 | 1.06 | 1.06 |
| | kd | 0.45 | 0.77 | 1.14 | 1.53 | 1.59 | 1.59 | 2.32 | **9.32** | 9.03 | 8.92 |
| | TCLock | 0.45 | 0.76 | 1.13 | 1.50 | 1.64 | 1.92 | 3.52 | 3.55 | 3.50 | 3.66 |
| | ShflLock | 0.45 | 0.77 | 1.16 | 1.54 | 1.53 | 1.53 | 1.40 | 1.50 | 1.29 | 1.28 |
| spin, hash table | Native | 0.90 | 1.66 | 2.43 | **3.15** | 3.06 | 3.32 | 2.80 | 2.61 | 1.59 | 1.49 |
| | kd | 0.90 | 1.66 | 2.43 | 3.15 | 3.08 | 3.06 | 6.76 | **7.05** | 5.91 | 5.86 |
| | TCLock | 0.90 | 1.65 | 2.41 | 3.11 | 2.40 | 2.49 | 4.04 | 3.82 | 3.00 | 2.86 |
| | ShflLock | 0.90 | 1.66 | 2.42 | 3.13 | 3.01 | 3.26 | 2.60 | 2.46 | 1.59 | 1.54 |
| mutex, list of 2 | Native | 1.35 | 2.71 | 4.06 | **4.66** | 3.30 | 3.26 | 3.29 | 3.09 | 1.88 | 1.79 |
| | kd | 1.35 | 2.70 | 4.05 | **5.33** | 3.64 | 3.89 | 4.96 | 4.85 | 4.59 | 4.55 |
| | TCLock | 1.36 | 2.71 | 4.05 | 2.44 | 2.45 | 2.88 | 3.08 | 3.13 | 2.92 | 2.95 |
| mutex, list of 8 | Native | 0.45 | 0.76 | 1.16 | **1.49** | 1.47 | 1.43 | 1.47 | 1.40 | 0.84 | 0.77 |
| | kd | 0.45 | 0.76 | 1.14 | 1.53 | 1.44 | 1.70 | 4.47 | **4.73** | 4.43 | 4.46 |
| | TCLock | 0.45 | 0.76 | 1.15 | 1.50 | 1.45 | 1.85 | 2.60 | 2.96 | 2.80 | 2.77 |
| mutex, hash table | Native | 0.90 | 1.65 | 2.41 | **3.10** | 2.78 | 2.75 | 2.49 | 2.31 | 1.48 | 1.39 |
| | kd | 0.90 | 1.65 | 2.40 | 3.10 | 2.86 | 3.02 | **4.10** | 3.83 | 3.48 | 3.36 |
| | TCLock | 0.90 | 1.65 | 2.41 | 3.08 | 1.99 | 2.36 | 2.84 | 2.83 | 2.27 | 2.24 |
| rwlock, list of 8 | Native | 0.45 | 0.77 | 1.16 | **1.52** | 1.37 | 1.40 | 1.35 | 1.40 | 0.93 | 0.89 |
| | kd | 0.45 | 0.76 | 1.15 | 1.51 | 1.36 | 1.35 | 1.34 | **9.33** | 1.13 | 8.58 |
| | TCLock | 0.45 | 0.76 | 1.15 | 1.50 | 1.48 | 1.78 | 1.99 | 2.05 | 2.03 | 2.02 |
| | deleg | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 100 % | 17 % | 100 % |
| rwsem, list of 8 | Native | 0.68 | 1.07 | **1.55** | 1.48 | 1.45 | 1.41 | 1.57 | 1.48 | 1.09 | 1.01 |
| | kd | 0.68 | 1.07 | 1.53 | 1.36 | 1.50 | 1.92 | **4.74** | 4.73 | 4.62 | 4.62 |
| | TCLock | 0.68 | 1.06 | 1.54 | 1.21 | 1.80 | 2.05 | 2.72 | 2.87 | 2.73 | 2.74 |

Delegated shares of the other profiles: 0 up to 6 workers, 0-96 % at 8,
98-100 % from 16.

* **Native** now scales up to 3-4 workers and then stays flat on one node
  (the queued spinlock hands over at a constant cost) or falls (mutex,
  rwlock: 4.66 -> 3.30 at 6 for the mutex list of 2); across the two nodes
  (48-60) every profile falls to 0.38-0.67 of its peak.
* **kd** runs plain while the queues are short (up to 6-8 workers: the
  entry needs 6 waiters behind the head), within a few percent of Native,
  and delegates from 16: then it keeps rising after Native's peak and stays
  there across the nodes, 2.4-9.6x Native at 60 workers (spin list of 8:
  8.92 against 1.06), 1.5-2.5x TCLock (4.2x on the rwlock list).
* **TCLock** also holds up across nodes (2.0-3.8 Mops/s at 60) but stays
  below kd from 16 workers, and drops below Native at 4-8 workers on the
  mutex profiles (mutex list of 2: 2.44 at 4 against Native's 4.66).
  **ShflLock** follows Native and falls across the nodes as Native does.
* **Open: rwlock writers flap.** The rwlock list of 8 delegates fully at 32
  and 60 (9.33 and 8.58) but not at 16 (0 %) and only 17 % at 48 (1.13):
  the sticky hot-lock rule of kdall43 covers spinlocks and mutexes, not the
  rwlock writers' entry.

## Follow-up (2026-11-27): kd's plateau, two cache lines, the rwlock points

### Why kd's flat level lies above Native's peak

Once kd delegates, every waiter queues and one combiner runs the sections
back to back, so the rate no longer depends on the workers: it is the
combiner's service rate, 1 / (kd's cost per section). Native's ceiling is
1 / (its serial cost per section): the lock word and the data move to the
next holder, one dependent miss after the other. From the cache-line
measurement of `../analysis-20261125-60cpu` section 6 (spin, list of 8):
Native 662 ns per section at 16 workers and 1010 ns at 60 (8 dependent
node misses of 75 ns on one socket, 110 ns across, plus the lock word),
kd 107-114 ns (the data stays in the combiner's cache; the next waiter's
node and packet are prefetched one section ahead; no dependent miss on
the holder's path). Hence kd's spin plateau of 8.9-9.4 Mops against
Native's 1.5. The spin plateau barely depends on the list length (9.5 /
7.3-7.7 / 8.9-9.3 Mops for 2 / 4 / 8 nodes), Native's falls with it.
The sleepable families (mutex, rwsem) level at 4.4-4.7 Mops (about 220
ns per section) for lists of 2 and 8 and for two lines alike: their
per-section protocol adds a claim and a full barrier per waiter
(ARCHITECTURE 4.3, LOCKS 4); not broken down further.

### Two cache lines per section (`*_c02_ncs`, run g2, `g2.jsonl`)

Array layout with 2 counters in blocks of their own: two independent
loads and stores, so a moving lock pays about one miss latency for both
(the list pays one per node in a row). Calibration (`ncs2.sh` n2,
`n2-c2.jsonl`): Native peaks at 4 workers with 512 rounds (0.72 us) in
every family. Grid as g1 (Native, kd, TCLock, ShflLock for spin; 130 runs,
every oracle passed, no handback, no kernel complaint, per-CPU lock bytes
0 of 64). Mops/s:

| profile | backend | 1 | 2 | 3 | 4 | 6 | 8 | 16 | 32 | 48 | 60 |
|---|---|---|---|---|---|---|---|---|---|---|---|
| spin, 2 lines | Native | 1.36 | 2.71 | 4.07 | **5.41** | 4.56 | 4.85 | 4.85 | 4.77 | 3.00 | 2.69 |
| | kd | 1.35 | 2.71 | 4.07 | 5.38 | 4.29 | 3.81 | 6.95 | 8.43 | 8.68 | **8.90** |
| | TCLock | 1.36 | 2.71 | 4.06 | 5.41 | 3.11 | 3.43 | 4.59 | 4.81 | 4.57 | 4.62 |
| | ShflLock | 1.35 | 2.71 | 4.06 | 5.41 | 3.97 | 3.99 | 4.05 | 4.04 | 2.63 | 2.58 |
| | kd deleg | 0 | 0 | 0 | 0 | 0 | 78 % | 98 % | 99 % | 100 % | 100 % |
| mutex, 2 lines | Native | 1.35 | 2.71 | 4.06 | **5.42** | 3.35 | 3.35 | 3.36 | 3.25 | 2.03 | 1.92 |
| | kd | 1.35 | 2.71 | 4.06 | **5.40** | 3.72 | 3.74 | 4.61 | 4.65 | 4.44 | 4.40 |
| | TCLock | 1.35 | 2.71 | 4.06 | 5.36 | 2.35 | 3.00 | 3.13 | 3.01 | 2.94 | 2.94 |
| rwlock, 2 lines | Native | 1.36 | 2.71 | 4.07 | **5.41** | 3.45 | 3.52 | 3.51 | 3.60 | 2.11 | 1.99 |
| | kd | 1.36 | 2.71 | 4.07 | 5.39 | 3.28 | 3.41 | 7.75 | **8.80** | 7.96 | 8.33 |
| | TCLock | 1.36 | 2.71 | 4.07 | 5.42 | 3.15 | 3.35 | 3.27 | 3.34 | 3.36 | 3.41 |
| rwsem, 2 lines | Native | 1.35 | 2.71 | 4.06 | **5.41** | 3.44 | 3.47 | 3.49 | 3.43 | 1.95 | 1.85 |
| | kd | 1.35 | 2.71 | 4.06 | **5.39** | 2.68 | 3.69 | 4.62 | 4.66 | 4.60 | 4.57 |
| | TCLock | 1.35 | 2.71 | 4.07 | 5.39 | 2.59 | 3.11 | 3.22 | 3.07 | 3.01 | 2.95 |

kd's delegated shares from 16 workers: 98-100 % in every family (rwsem
94 % already at 6).

* Native peaks at 4 workers (5.41-5.42: the non-critical section bounds
  it, 4 / 0.74 us) and falls to 3.3-4.9 on one node, 1.9-2.7 across.
* kd: at Native up to 4 workers (plain), below it in the switch-over at
  6-8 (spin 3.81 against 4.85 at 8 with 78 % delegated; rwsem 2.68
  against 3.44 at 6), then 2.3-4.2x Native at 60. With two lines the
  spin and rwlock plateaus (8.3-8.9) lie above Native's peak; the mutex
  and rwsem plateaus (4.4-4.7) lie below Native's peak at 4 but above
  everything Native does from 6 workers on.
* TCLock drops below Native from 6 workers in every family; ShflLock
  follows Native.

### Why the rwlock list of 8 delegated at 32 and 60 but not at 16 and 48

In-boot A/B (`ncs2.sh` n2, `n2-rw.jsonl`; kd only, 2 rounds alternating),
rwlock list of 8 with 1536 rounds, Mops/s (share delegated):

| setting | 16 | 32 | 48 | 60 |
|---|---|---|---|---|
| defaults (`kd_deleg_cool` 64) | 1.39 / 1.33 (0.1 %) | 9.37 / 9.36 | 1.14 / 1.45 (25-43 %) | 8.60 / 8.56 |
| `kd_deleg_cool` 255 | 1.33 / 1.33 (0.3 %) | 9.36 / 9.37 | **8.74 / 8.82** (99.7 %) | 8.66 / 8.59 |
| `kd_adapt` 0 (always offer) | **3.51 / 3.54** (83.5 %) | 9.35 / 9.36 | 8.73 / 8.75 | 6.56 / 8.66 |

rwlock (and rwsem) writers have no mode; they offer while the lock is hot
(`kd_hot()`), and the hot state follows queue samples: deep ones (6
waiters behind a new queue head, 3 in a row, sampled once in 128 head
promotions per CPU) make it hot, shallow ones (`kd_hot_stay()` at every
contended acquisition of a hot lock: nobody behind the head) cool it after
`kd_deleg_cool` in a row. Once the writers delegate, the combiner serves
a section in about 0.11 us. At 16 workers the writers arrive slower than
that (16 / 2.2 us = 7.3 M sections a second against a service rate of
about 9 M): every session empties the queue, the next head finds nobody
behind it, and each session counts one shallow sample. The lock turns
cold within 64 (or 255) sessions, the writers stop offering, and in plain
mode the queue needs 3 deep samples in a row again; the run spends 99.6 %
of its sections in plain mode at Native's rate. At 32 and 60 workers the
writers arrive faster than the combiner serves, the queue never empties,
and the lock stays hot. 48 is in between: occasional short queues (NUMA
deferral, era gates) reach 64 shallow samples in a row now and then;
with 255 they do not. With two lines (above) the rwlock delegates fully
from 16 workers: there the arrival rate (16 / 0.74 us = 21.6 M) exceeds
the service rate. The sticky rule of kdall43 covers spinlocks and
mutexes, not the writers of rwlock and rwsem.

Not changed yet. A direction: for writer queues, judge a hot lock by the
sessions instead of by the next head (a session that served several
waiters counts as deep, as a spinlock session keeps its mode), so that a
queue emptied by delegation does not count against it.

## The classic shape (2026-11-30): rise, peak, fall, lower across NUMA

The user: Native should rise, peak, fall quickly and settle lower across
NUMA, as lock papers show, with workloads like theirs, and kd should keep
its advantage.

### What the papers use

| paper | nano / micro benchmark |
|---|---|
| TCLocks (OSDI '23) | rcuht: one lock over a hash table (1024 buckets, 4096 entries), spinlock 100 % writes, rwsem 1 % / 20 %; no work outside the lock |
| CNA (EuroSys '19) | a key-value map on an AVL tree under one lock (key range 1024, 80 % lookups); non-critical work as a pseudo-random-number loop, varied |
| CST (ATC '17) | a hash table lookup (rwsem); one cache line updated by many threads (mutex) |
| ShflLock (SOSP '19) | will-it-scale and FxMark micro-benchmarks on one lock, plus a nano benchmark |

CNA observes for MCS: "the performance of the MCS lock drops abruptly
between one and two threads, as the lock becomes contended with threads
running on different sockets ... Beyond two threads, the performance of
the MCS stays mostly flat" (their threads alternate between sockets). A
queue spinlock (Linux's qspinlock is MCS-based) hands over at a constant
cost once it is saturated, so on one node it stays flat after its peak
and falls across nodes; the blocking and reader-writer locks also fall
right after the peak (spinning turns into sleeping and waking).

### Changes

* Longer non-critical sections, so Native peaks later (6-12 workers) and
  the fall after the peak and the fall across NUMA both show. Fixed lengths:
  `run_nano.py --post-rand` (new, `struct kdb_run.post_rand`: rounds
  uniform in [0, 2 x post]) rounds the peak off (sweep `ncs3.sh` s3,
  `s3.jsonl`: mutex with two lines peaks at 4.90 fixed, 3.67 random).
* Profiles `*_cls` (`run_grid.py --profiles classic`) after the papers:
  two shared cache lines updated per section (CST / MutexBench style:
  spin 1150, mutex 1700, rwlock 1150, rwsem 1150 rounds), the rcuht hash
  table (spin and mutex, 1900), a dependent path of 8 nodes as in an AVL
  lookup (spin, 1536).

### Grid g3 (`g3.jsonl`, kdnat24)

Native, kd, TCLock (and ShflLock for spin) alternating at every point, 15
worker counts, 2 s after 0.5 s warm-up; 360 runs, every oracle passed, no
handback, no kernel complaint, per-CPU lock bytes 0 of 64. Mops/s:

| profile | backend | 1 | 4 | 8 | 10 | 12 | 16 | 24 | 32 | 40 | 48 | 60 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| spin, 2 lines | Native | 0.60 | 2.42 | 4.82 | 4.63 | 4.90 | 4.88 | 4.96 | 4.84 | 3.62 | 3.18 | 2.98 |
| | kd | 0.60 | 2.42 | 4.81 | 4.21 | 4.19 | 5.62 | 7.76 | 8.29 | 8.46 | 8.76 | **8.80** |
| | TCLock | 0.60 | 2.42 | 4.81 | 3.69 | 3.67 | 4.57 | 4.83 | 4.79 | 4.56 | 4.53 | 4.61 |
| | ShflLock | 0.60 | 2.42 | 4.82 | 4.11 | 4.13 | 4.16 | 4.17 | 4.13 | 2.64 | 2.39 | 2.32 |
| spin, hash table | Native | 0.36 | 1.39 | 2.73 | 2.85 | **2.86** | 2.78 | 2.70 | 2.58 | 1.75 | 1.56 | 1.52 |
| | kd | 0.36 | 1.39 | 2.73 | 2.82 | 2.91 | 3.58 | 5.33 | **6.97** | 6.03 | 5.31 | 5.56 |
| | TCLock | 0.36 | 1.39 | 2.60 | 2.32 | 2.49 | 3.12 | 3.90 | 3.87 | 3.43 | 2.82 | 2.93 |
| | ShflLock | 0.36 | 1.39 | 2.72 | 2.74 | 2.93 | 2.70 | 2.50 | 2.46 | 1.64 | 1.49 | 1.44 |
| spin, path of 8 | Native | 0.45 | **1.54** | 1.49 | 1.49 | 1.59 | 1.56 | 1.54 | 1.53 | 1.10 | 1.05 | 1.08 |
| | kd | 0.45 | 1.53 | 1.44 | 1.54 | 1.99 | 2.21 | 6.75 | **9.30** | 9.10 | 9.05 | 8.94 |
| | TCLock | 0.45 | 1.53 | 1.92 | 2.29 | 2.66 | 3.77 | 3.97 | 3.87 | 3.78 | 3.67 | 3.86 |
| | ShflLock | 0.45 | 1.53 | 1.47 | 1.41 | 1.42 | 1.41 | 1.44 | 1.46 | 1.26 | 1.32 | 1.26 |
| mutex, 2 lines | Native | 0.41 | 1.63 | 3.27 | 4.08 | **4.89** | 3.30 | 3.29 | 3.20 | 2.17 | 1.97 | 1.89 |
| | kd | 0.41 | 1.63 | 3.27 | 4.08 | 4.63 | 4.16 | **4.70** | 4.68 | 4.55 | 4.46 | 4.38 |
| | TCLock | 0.41 | 1.63 | 3.27 | 4.07 | 2.68 | 3.07 | 3.11 | 3.07 | 3.01 | 3.06 | 2.98 |
| mutex, hash table | Native | 0.36 | 1.39 | **2.71** | 2.68 | 2.64 | 2.51 | 2.42 | 2.35 | 1.60 | 1.45 | 1.38 |
| | kd | 0.36 | 1.39 | 2.70 | 2.62 | 2.65 | 3.70 | **3.93** | 3.82 | 3.37 | 3.17 | 3.32 |
| | TCLock | 0.36 | 1.39 | 2.42 | 1.94 | 2.32 | 2.79 | 2.88 | 2.83 | 2.48 | 2.31 | 2.27 |
| rwlock, 2 lines | Native | 0.60 | 2.42 | **4.82** | 3.55 | 3.52 | 3.50 | 3.63 | 3.61 | 2.39 | 2.14 | 2.05 |
| | kd | 0.60 | 2.42 | 4.81 | 3.39 | 3.42 | 5.47 | 7.70 | **8.38** | 5.54 | 6.35 | 7.69 |
| | TCLock | 0.60 | 2.42 | 4.82 | 3.53 | 3.47 | 3.40 | 3.51 | 3.51 | 3.44 | 3.43 | 3.46 |
| rwsem, 2 lines | Native | 0.60 | 2.41 | **4.81** | 3.19 | 3.20 | 3.13 | 3.30 | 3.28 | 2.15 | 1.96 | 1.88 |
| | kd | 0.60 | 2.41 | 4.72 | 3.20 | 3.93 | 4.65 | 4.72 | 4.68 | 4.59 | 4.61 | 4.59 |
| | TCLock | 0.60 | 2.42 | 4.75 | 2.79 | 3.05 | 3.09 | 3.12 | 3.06 | 2.95 | 3.00 | 2.94 |

kd's delegated share: 0 while plain (up to 8-10 workers), 37-70 % at 10-12
in the spin profiles, 94-100 % from 16 (rwlock 89 % at 40).

* **Native**: the blocking and reader-writer locks with two lines rise to
  their peak at 8-12 workers, lose 26-34 % right after it (mutex 4.89 ->
  3.30, rwlock 4.82 -> 3.55, rwsem 4.81 -> 3.19), stay there on the node
  and fall again across NUMA to 0.39-0.43 of the peak; the hash tables
  (spin and mutex) peak at 8-12, fall slowly on the node and across NUMA
  to 0.51-0.53; the spin profiles with lines or a path stay flat on the
  node after the peak (MCS) and fall across NUMA to 0.60-0.68.
* **kd** follows Native while plain, dips 5-14 % below it in the
  switch-over (spin 2 lines at 10-12, rwlock at 10), then rises past
  Native's peak and keeps its level across NUMA: at 60 workers 3.0x
  (spin 2 lines), 3.7x (hash table), 8.3x (path of 8), 2.3x (mutex 2
  lines), 2.4x (mutex hash table), 3.8x (rwlock), 2.4x (rwsem) Native, and
  1.5-2.3x TCLock.
* **TCLock** holds across NUMA but stays below kd from 16 workers and drops
  below Native at 10-12 in most profiles; **ShflLock** follows Native.

### kd weaknesses that longer non-critical sections show (sweep s3)

* **The queue drains**: with 3.8 k rounds (5.4 us) on the path of 8, the
  combiner (0.11 us a section) serves faster than the waiters arrive, every
  session empties the queue (4-15 sections a session at 12-32 workers),
  the lock goes idle, the next owner pulls the data again, and 30-50 % of
  the sections run plain (kd 1.7-2.6 Mops against a possible 5.9 at 32).
  The rwlock writers' hot state (Follow-up above) is the same effect.
* **NUMA order churns**: with 2.3 k rounds on two lines at 40-60 workers,
  98 % delegated but 3.8-3.9 Mops (6.8 at 32): 1.7-2.0 M deferrals of
  remote waiters, sessions of about 50 sections, so the combiner role
  changes node often and the data crosses with it; with 1150 rounds the
  sessions are 1 500-3 000 sections long and the rate 8.8.

## A file's lock list as a nano benchmark (2026-11-30, `ncs_rg.sh` rg1)

The user's workload, like the lock list OFD and POSIX locks keep under a
file's `flc_lock`: one exclusive lock over a list of 16 disjoint fixed
ranges ordered by offset (each entry in a block of its own, as `file_lock`
objects are); per iteration a worker asks whether a probe overlaps any
range (the first fixed range: found at the first entry; the last: after
16 entries; a gap: the whole list); every eighth iteration it appends its
own range, asks for it, removes it and asks again: 10 queries, one
insertion, one removal per eight iterations, each its own lock
acquisition, then `private_work(K)`. Implemented as `KDB_LAYOUT_RANGES`
(`kd_bench_uapi.h`, `kd_bench.c` `kdb_rg_op()` / `kdb_rg_step()`;
`run_nano.py --layout ranges`; profiles `*_rg_p<K>`). Every query answer is
checked (a wrong one is a mismatch), and after the run the list must hold
exactly the 16 fixed ranges in order (a worker finishes its iteration
before it stops). The section's inputs come in its arguments, not from
per-CPU data.

Grid rg1 (`rg1.jsonl`): Native, kd, TCLock (and ShflLock for spin)
alternating at every point, K = 0 (back-to-back), 512 and 1536 rounds
(0.7 / 2.2 us), 15 worker counts, 2 s after 0.5 s warm-up; 495 runs,
every check passed, no handback, no kernel complaint, per-CPU lock bytes
0 of 64. Mops/s (lock operations per second):

| profile | backend | 1 | 2 | 4 | 8 | 12 | 16 | 32 | 40 | 60 |
|---|---|---|---|---|---|---|---|---|---|---|
| spin, K=0 | Native | 46.3 | 6.79 | 4.91 | 4.97 | 4.84 | 4.65 | 4.35 | 2.87 | 2.61 |
| | kd | 44.3 | 6.75 | 5.12 | 7.35 | 9.16 | 9.32 | 8.92 | 7.87 | 8.43 |
| | TCLock | 50.5 | 6.59 | 3.59 | 4.91 | 4.99 | 5.03 | 4.98 | 4.78 | 4.74 |
| | ShflLock | 51.4 | 7.82 | 3.99 | 4.07 | 3.97 | 3.58 | 3.14 | 8.47 | 7.51 |
| spin, K=1536 | Native | 0.68 | 1.35 | 2.69 | **5.25** | 4.47 | 4.35 | 3.95 | 2.35 | 1.97 |
| | kd | 0.68 | 1.35 | 2.69 | 4.84 | 4.61 | 5.87 | **9.08** | 8.76 | 8.75 |
| | TCLock | 0.68 | 1.34 | 2.69 | 4.06 | 4.19 | 4.78 | 4.92 | 4.68 | 4.69 |
| | ShflLock | 0.68 | 1.35 | 2.69 | 5.26 | 4.08 | 3.94 | 3.08 | 3.33 | 2.95 |
| mutex, K=0 | Native | 37.4 | 7.45 | 7.82 | 7.85 | 7.75 | 7.73 | 7.39 | 5.42 | 3.97 |
| | kd | 44.8 | 4.28 | 4.44 | 4.23 | 4.38 | 4.44 | 4.32 | 4.15 | 4.07 |
| | TCLock | 49.3 | 9.96 | 9.37 | 3.39 | 3.08 | 3.08 | 2.95 | 3.04 | 2.82 |
| mutex, K=1536 | Native | 0.67 | 1.34 | 2.68 | **4.95** | 3.91 | 3.87 | 3.88 | 2.68 | 2.22 |
| | kd | 0.67 | 1.34 | 2.68 | 4.87 | 3.89 | 4.42 | 4.34 | 4.18 | 4.09 |
| | TCLock | 0.68 | 1.34 | 2.68 | 3.89 | 2.97 | 2.98 | 2.90 | 2.79 | 2.78 |
| rwlock, K=0 | Native | 50.3 | 6.83 | 6.78 | 6.68 | 6.47 | 6.31 | 5.18 | 2.93 | 2.28 |
| | kd | 46.4 | 6.86 | 7.33 | 7.51 | 9.23 | 9.35 | 8.99 | 7.95 | 8.41 |
| | TCLock | 46.5 | 6.09 | 6.58 | 3.61 | 3.60 | 3.57 | 3.34 | 3.75 | 3.61 |
| rwlock, K=1536 | Native | 0.68 | 1.35 | 2.69 | **4.98** | 3.94 | 3.91 | 3.73 | 2.26 | 1.81 |
| | kd | 0.68 | 1.35 | 2.69 | 5.13 | 4.28 | 5.61 | **9.10** | 8.67 | 8.69 |
| | TCLock | 0.67 | 1.34 | 2.68 | 4.66 | 3.49 | 3.34 | 3.16 | 3.13 | 3.09 |
| rwsem, K=0 | Native | 34.3 | 4.56 | 6.72 | 6.63 | 6.20 | 5.95 | 4.63 | 3.74 | 3.18 |
| | kd | 45.7 | 3.48 | 5.46 | 4.25 | 4.45 | 4.48 | 4.34 | 4.23 | 4.20 |
| | TCLock | 30.3 | 4.14 | 2.55 | 3.14 | 3.08 | 3.03 | 2.85 | 2.90 | 2.75 |
| rwsem, K=1536 | Native | 0.67 | 1.34 | 2.68 | **4.75** | 3.94 | 3.85 | 3.55 | 2.28 | 1.92 |
| | kd | 0.67 | 1.34 | 2.68 | 4.62 | 3.86 | 4.42 | 4.34 | 4.09 | 4.21 |
| | TCLock | 0.67 | 1.34 | 2.66 | 3.10 | 3.00 | 3.03 | 2.87 | 2.77 | 2.77 |

K = 512 (`rg1.jsonl`) lies between: Native peaks at 4 workers (spin 5.23,
mutex 5.85), kd at 60 8.51 (spin) and 4.07 (mutex). kd's delegated share
from 16 workers: 92-100 %.

* **Usable as a nano benchmark, with K > 0.** With 512 or 1536 rounds
  Native has the classic shape in every family: it rises to a peak at 4-8
  workers, falls 11-29 % right after it, slides on the node and falls
  across NUMA to 0.36-0.45 of the peak. Back-to-back (K = 0) every lock is
  fastest with one worker (34-51 Mops: the list stays in one cache) and
  loses 80-87 % at two.
* **kd** with K > 0: at Native's level while plain, then rising past
  Native's peak; at 60 workers spin 4.4x Native (1.9x TCLock), rwlock
  4.8x (2.8x), mutex 1.8x (1.5x), rwsem 2.2x (1.5x). The spin and rwlock
  plateaus (9.1-9.4 Mops, about 107 ns an operation) do not depend on how
  far a query walks: the combiner keeps the 16-20 entries in its cache,
  whereas a moving lock pulls each entry it walks.
* **K = 0, blocking locks: Native's mutex and rwsem are ahead of kd on one
  node** (mutex 7.4-7.9 against 4.2-4.4 Mops at 4-32 workers; rwsem
  4.6-6.8 against 4.3-4.5) and about level across nodes (mutex 3.97 / 4.07
  at 60; rwsem 3.18 / 4.20). Back-to-back, the task that releases the
  lock takes it again at once through the fast path before the waiter it
  woke runs, so the list stays in its cache for many operations in a row
  (unfair, but fast); kd serves the waiters in order, each a sleeping
  waiter (about 220 ns an operation, as in the other profiles). With work
  between the operations the releasing task is not back in time and the
  advantage is gone (K = 512, 1536).

### K = 1024 (run rg2, `rg2.jsonl`)

1024 rounds (about 1.4 us) after each iteration, the same grid (195 runs,
every check passed, no handback, `hb_region` and `done_in_region` 0, no
kernel complaint, per-CPU lock bytes 0 of 64). Mops/s:

| profile | backend | 1 | 2 | 4 | 6 | 8 | 12 | 16 | 24 | 32 | 40 | 48 | 60 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| spin | Native | 1.01 | 2.02 | 4.03 | **5.97** | 4.89 | 4.94 | 4.76 | 4.35 | 3.77 | 2.46 | 2.23 | 2.01 |
| | kd | 1.01 | 2.02 | 4.02 | 5.86 | 4.49 | 5.50 | 7.43 | **9.48** | 9.06 | 8.67 | 8.49 | 8.69 |
| | TCLock | 1.01 | 2.02 | 4.01 | 5.36 | 4.06 | 4.59 | 5.02 | 5.07 | 4.92 | 4.69 | 4.82 | 4.71 |
| | ShflLock | 1.01 | 2.02 | 4.02 | 5.95 | 5.13 | 4.08 | 3.78 | 3.30 | 2.97 | 3.45 | 3.18 | 3.01 |
| mutex | Native | 1.01 | 2.01 | 4.01 | **5.68** | 4.27 | 4.20 | 4.15 | 4.15 | 4.00 | 2.75 | 2.45 | 2.31 |
| | kd | 1.01 | 2.01 | 4.01 | **5.65** | 4.34 | 4.27 | 4.44 | 4.43 | 4.32 | 4.12 | 4.17 | 4.05 |
| | TCLock | 1.01 | 2.02 | 4.01 | 5.22 | 3.00 | 3.18 | 3.11 | 3.10 | 2.94 | 2.85 | 2.89 | 2.78 |
| rwlock | Native | 1.01 | 2.02 | 4.03 | **5.94** | 5.35 | 4.41 | 4.29 | 4.08 | 3.78 | 2.37 | 2.12 | 1.92 |
| | kd | 1.01 | 2.02 | 4.02 | 5.82 | 4.66 | 5.47 | 7.44 | **9.38** | 9.03 | 8.59 | 8.35 | 8.66 |
| | TCLock | 1.01 | 2.02 | 4.01 | 5.56 | 4.13 | 3.78 | 3.58 | 3.41 | 3.25 | 3.18 | 3.31 | 3.12 |
| rwsem | Native | 1.01 | 2.01 | 4.00 | **5.39** | 4.17 | 4.02 | 3.93 | 3.84 | 3.57 | 2.39 | 2.13 | 1.95 |
| | kd | 1.01 | 2.01 | 4.01 | **5.48** | 3.33 | 4.28 | 4.46 | 4.43 | 4.30 | 4.04 | 4.24 | 4.15 |
| | TCLock | 1.01 | 2.00 | 3.93 | 3.46 | 2.67 | 2.99 | 2.97 | 2.96 | 2.87 | 2.77 | 2.79 | 2.75 |

kd's delegated share: 0 up to 6 workers, 13-84 % at 8, 71-100 % at
10-12, 98-100 % from 16.

Native peaks at 6 workers in every family, falls 18-25 % at 8 (rwlock
10 % at 8, 24 % at 10), slides
on the node and falls across NUMA to 0.32-0.41 of the peak. kd at 60
workers: spin 4.3x Native (1.8x TCLock), rwlock 4.5x (2.8x), rwsem 2.1x
(1.5x), mutex 1.8x (1.5x); spin and rwlock peak at 9.4-9.5 Mops, above
Native's peak (6.0), mutex and rwsem level at 4.0-4.5 below it. kd dips
below Native in the switch-over at 8-10 workers (spin 4.49 against 4.89,
rwsem 3.33 against 4.17 at 8).
