# Nano: linked-list sections and TCLock's rcuht, Native / kd / TCLock, four locks (2026-11-24)

**nl2 is the current result** (lists of 2, 4 and 8 nodes, the user's limit,
and TCLock's rcuht hash table); nl1 below it used 4, 16 and 64 nodes.

## nl2: lists of 2/4/8 nodes and rcuht

Same setup as nl1 (below): `kdnat22`, Native / kd / TCLock alternating per
point, 1-60 workers (worker i on CPU i), one round, 792 runs; every data
oracle passed (list: no torn read, counter sum; rcuht: after each run 4096
distinct values in range, each in its bucket); no kernel complaint
(`data/nl2.jsonl`, `data/nl2-tables.md`, `data/nl2-kd-counts.md`).

**rcuht** (`run_grid.py --profiles ht`, layout `ht`): TCLock's benchmark
(rs3lab/TCLocks bbfb9f00, src/kernel/rcuht, rcuhashbash) in its table-lock
form, ported into `kd_bench`: one lock over 1024 buckets and 4096 entries,
values in [0, 8192); a write moves the entry of a random value to another
random value (two bucket walks, unlink, insert), a read looks one up, both
under the lock; the values are drawn before the lock and nothing else runs
between operations, as upstream's thread loop. Profiles as upstream's
scripts: spin and mutex writes only, rwsem (and rwlock) 1 % and 20 %
writes, and writes only for the rw families.

| profile | 8: Native / kd / TCLock | kd/Nat | kd/TC | 16 | kd/Nat | kd/TC | 32 | kd/Nat | kd/TC | 60 | kd/Nat | kd/TC |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| spin_l02 | 5.12 / 5.42 / 4.09 | 1.1x | 1.3x | 5.13 / 7.42 / 4.39 | 1.4x | 1.7x | 5.04 / 6.94 / 4.27 | 1.4x | 1.6x | 3.48 / 9.60 / 3.89 | 2.8x | 2.5x |
| spin_l04 | 2.66 / 3.61 / 3.90 | 1.4x | 0.9x | 2.90 / 6.21 / 4.06 | 2.1x | 1.5x | 2.71 / 6.01 / 4.15 | 2.2x | 1.4x | 1.94 / 9.27 / 3.75 | 4.8x | 2.5x |
| spin_l08 | 1.57 / 2.87 / 3.68 | 1.8x | 0.8x | 1.65 / 8.12 / 3.84 | 4.9x | 2.1x | 1.54 / 6.12 / 4.00 | 4.0x | 1.5x | 1.05 / 9.62 / 3.65 | 9.2x | 2.6x |
| mutex_l02 | 3.12 / 4.44 / 3.00 | 1.4x | 1.5x | 3.37 / 4.72 / 2.99 | 1.4x | 1.6x | 3.28 / 4.73 / 2.96 | 1.4x | 1.6x | 2.04 / 4.54 / 2.90 | 2.2x | 1.6x |
| mutex_l04 | 2.81 / 4.23 / 2.89 | 1.5x | 1.5x | 2.20 / 4.67 / 2.96 | 2.1x | 1.6x | 2.38 / 4.68 / 2.80 | 2.0x | 1.7x | 1.63 / 4.49 / 2.77 | 2.8x | 1.6x |
| mutex_l08 | 1.36 / 4.35 / 2.81 | 3.2x | 1.6x | 1.45 / 4.70 / 2.77 | 3.2x | 1.7x | 1.39 / 4.73 / 2.73 | 3.4x | 1.7x | 0.98 / 4.45 / 2.70 | 4.6x | 1.6x |
| rwlock_l02_w100 | 3.33 / 3.27 / 3.19 | 1.0x | 1.0x | 3.35 / 7.79 / 3.18 | 2.3x | 2.5x | 3.17 / 9.35 / 3.15 | 2.9x | 3.0x | 1.94 / 9.38 / 3.08 | 4.8x | 3.0x |
| rwlock_l04_w100 | 2.47 / 2.61 / 2.85 | 1.1x | 0.9x | 2.54 / 7.89 / 2.80 | 3.1x | 2.8x | 2.47 / 8.52 / 2.83 | 3.5x | 3.0x | 1.34 / 8.89 / 2.82 | 6.6x | 3.2x |
| rwlock_l08_w100 | 1.56 / 1.50 / 2.21 | 1.0x | 0.7x | 1.53 / 10.18 / 2.05 | 6.7x | 5.0x | 1.46 / 9.75 / 2.12 | 6.7x | 4.6x | 0.91 / 9.52 / 2.14 | 10.5x | 4.4x |
| rwlock_l08_w20 | 3.35 / 3.57 / 3.22 | 1.1x | 1.1x | 3.60 / 4.34 / 3.73 | 1.2x | 1.2x | 3.41 / 4.09 / 3.65 | 1.2x | 1.1x | 2.20 / 3.99 / 3.63 | 1.8x | 1.1x |
| rwsem_l02_w100 | 3.40 / 4.50 / 3.14 | 1.3x | 1.4x | 3.38 / 4.74 / 2.97 | 1.4x | 1.6x | 3.05 / 4.72 / 2.90 | 1.5x | 1.6x | 1.78 / 4.66 / 2.86 | 2.6x | 1.6x |
| rwsem_l04_w100 | 2.84 / 4.40 / 2.85 | 1.6x | 1.5x | 2.75 / 4.71 / 2.80 | 1.7x | 1.7x | 2.66 / 4.69 / 2.78 | 1.8x | 1.7x | 1.72 / 4.62 / 2.74 | 2.7x | 1.7x |
| rwsem_l08_w100 | 1.52 / 4.39 / 2.90 | 2.9x | 1.5x | 1.55 / 4.69 / 2.77 | 3.0x | 1.7x | 1.49 / 4.67 / 2.68 | 3.1x | 1.7x | 1.09 / 4.54 / 2.75 | 4.2x | 1.7x |
| rwsem_l08_w20 | 2.15 / 4.68 / 3.86 | 2.2x | 1.2x | 2.11 / 5.68 / 5.40 | 2.7x | 1.1x | 2.05 / 5.67 / 6.17 | 2.8x | 0.9x | 1.15 / 5.47 / 4.42 | 4.8x | 1.2x |
| spin_ht_w100 | 3.12 / 5.35 / 4.23 | 1.7x | 1.3x | 2.94 / 7.76 / 4.29 | 2.6x | 1.8x | 2.74 / 7.13 / 3.84 | 2.6x | 1.9x | 1.67 / 5.89 / 2.84 | 3.5x | 2.1x |
| mutex_ht_w100 | 7.38 / 3.91 / 2.77 | 0.5x | 1.4x | 7.06 / 4.02 / 2.80 | 0.6x | 1.4x | 6.56 / 3.81 / 2.82 | 0.6x | 1.4x | 3.52 / 3.36 / 2.29 | 1.0x | 1.5x |
| rwlock_ht_w100 | 3.82 / 6.61 / 2.93 | 1.7x | 2.3x | 3.29 / 7.83 / 2.89 | 2.4x | 2.7x | 3.01 / 6.96 / 2.75 | 2.3x | 2.5x | 1.71 / 5.66 / 2.30 | 3.3x | 2.5x |
| rwsem_ht_w100 | 6.03 / 3.91 / 2.89 | 0.6x | 1.4x | 5.69 / 4.02 / 2.81 | 0.7x | 1.4x | 5.17 / 3.82 / 2.82 | 0.7x | 1.4x | 2.41 / 3.22 / 2.16 | 1.3x | 1.5x |
| rwlock_ht_w20 | 8.34 / 7.97 / 5.54 | 1.0x | 1.4x | 7.75 / 7.09 / 5.37 | 0.9x | 1.3x | 6.92 / 6.46 / 5.37 | 0.9x | 1.2x | 5.03 / 5.63 / 4.92 | 1.1x | 1.1x |
| rwlock_ht_w1 | 15.53 / 15.23 / 14.70 | 1.0x | 1.0x | 15.09 / 15.06 / 14.42 | 1.0x | 1.0x | 14.91 / 15.09 / 14.90 | 1.0x | 1.0x | 13.14 / 14.27 / 14.65 | 1.1x | 1.0x |
| rwsem_ht_w20 | 2.82 / 7.84 / 6.74 | 2.8x | 1.2x | 2.80 / 8.21 / 7.29 | 2.9x | 1.1x | 2.58 / 8.43 / 7.67 | 3.3x | 1.1x | 1.42 / 7.39 / 5.67 | 5.2x | 1.3x |
| rwsem_ht_w1 | 7.19 / 15.23 / 15.63 | 2.1x | 1.0x | 6.79 / 15.31 / 14.69 | 2.3x | 1.0x | 5.51 / 14.04 / 15.77 | 2.5x | 0.9x | 3.67 / 13.54 / 14.91 | 3.7x | 0.9x |


* **Lists (2-8 nodes)**: kd over Native 1.1-10.5x, rising with nodes and
  workers; over TCLock 1.3-5.0x from 16 workers (rwlock writers 2.5-5.0x).
  At 8 workers TCLock leads for spin l04/l08 and rwlock writers l04/l08
  (0.7-0.9x), where kd delegates part (spin 47-59 %) or none (rwlock
  writers) of the sections: its entry rules need a deeper queue.
* **rcuht, spin and rwlock writers**: kd 1.7-3.5x Native, 1.3-2.7x TCLock.
* **rcuht, rwsem with readers (1 %, 20 % writes)**: kd 2.1-5.2x Native;
  against TCLock 0.9-1.3x.
* **rcuht, rwlock with readers**: at parity with both (0.9-1.1x): readers
  are not delegated and the writers between them form 2-section sessions.
* **rcuht, mutex and rwsem writes only: kd 0.5-0.7x Native at 8-32
  workers, 1.0-1.3x at 60; TCLock is lower still (0.4x).** The section is
  about 50 ns (one worker does 20 M operations per second) and the workers
  do nothing between operations. Native's mutex and rwsem let the releasing
  thread take the lock again at once while its data is in its cache:
  least over most operations per worker 0.31 (mutex, 32 workers) and 0.59
  (rwsem), where kd gives 0.93-0.96 and TCLock 0.96-0.99. A fair handover
  costs kd about 250 ns per section; for a 50-ns section that is more than
  the transfer it saves.

## nl1: lists of 4/16/64 nodes

The user asked (2026-11-24) for nano cases built to favour kdlock, for
example cache lines reached through a linked list, compared with Linux's
native locks and the original TCLock for all four locks, with more points.

## The case

`kd_bench` layout `list` (`KDB_LAYOUT_LIST`, `run_nano.py --layout list`):
the protected data is a linked list of N nodes, each in a 128-byte block of
its own, picked at random among eight times as many blocks and linked in
that random order (rebuilt per run). A write section walks the list and
increments every node; a read section (rwlock, rwsem) walks it and checks
that all nodes are equal. Each load depends on the one before. A lock whose
holder moves to another CPU every time pays one cache miss per node, in a
row; a combiner keeps the nodes in its own cache. The data oracle of every
run (no torn read, counter sum = writes x N) passed: 504 runs, 0 failures,
no kernel complaint.

Profiles (`run_grid.py --profiles list`): spin and mutex with 4, 16, 64
nodes; rwlock and rwsem writers only with 4, 16, 64 nodes, and with 20 %
writes at 16. Work between operations (`post`): 64 register rounds for
spin, 256 for the others.

## Setup

* Kernel `kdnat22`: the native twin of kdall41 (commit 0479bca3 plus the
  bench change), CONFIG_KDLOCK on, CONFIG_KDLOCK_ALL off (the "native"
  locks are Linux's), CONFIG_KDLOCK_STATS on. Host A at 2.8 GHz.
* TCLock: the original modules (`tclock_backend`, TCLOCK_NUMA=1) and the
  bench with that backend (`bench/vm/tcbuild.sh`).
* Worker i on CPU i: up to 32 workers on node 0, then node 1 (40 = 32+8,
  60 = 32+28). 1 2 4 8 12 16 24 32 40 48 56 60 workers; the three backends
  alternate at every point; 2 s per run after 1 s warm-up; one round. The
  daemon delegates the bench module only (`bench/allow/kd_bench.txt`),
  images published in a warm-up before the grid.
* `nano_list.sh`, data `data/nl1.jsonl`, all points `data/nl1-tables.md`
  (`bench/grid_table.py`), kd counters `data/nl1-kd-counts.md`.

## Results (Mops/s)

| profile | 8: Native / kd / TCLock | kd/Nat | kd/TC | 32: Native / kd / TCLock | kd/Nat | kd/TC | 60: Native / kd / TCLock | kd/Nat | kd/TC |
|---|---|---|---|---|---|---|---|---|---|
| spin_l04 | 2.81 / 3.52 / 3.96 | 1.3x | 0.9x | 2.67 / 6.26 / 4.18 | 2.3x | 1.5x | 1.93 / 9.54 / 3.77 | 4.9x | 2.5x |
| spin_l16 | 0.88 / 2.36 / 3.35 | 2.7x | 0.7x | 0.84 / 8.90 / 3.51 | 10.6x | 2.5x | 0.57 / 8.71 / 3.36 | 15.3x | 2.6x |
| spin_l64 | 0.23 / 4.86 / 2.80 | 21.0x | 1.7x | 0.22 / 4.75 / 2.76 | 21.7x | 1.7x | 0.16 / 4.69 / 2.64 | 30.0x | 1.8x |
| mutex_l04 | 2.73 / 4.37 / 2.85 | 1.6x | 1.5x | 2.15 / 4.69 / 2.85 | 2.2x | 1.6x | 1.59 / 4.45 / 2.72 | 2.8x | 1.6x |
| mutex_l16 | 0.79 / 4.04 / 2.70 | 5.1x | 1.5x | 0.79 / 4.38 / 2.64 | 5.5x | 1.7x | 0.51 / 4.18 / 2.62 | 8.2x | 1.6x |
| mutex_l64 | 0.23 / 3.11 / 2.04 | 13.4x | 1.5x | 0.22 / 3.02 / 1.97 | 13.5x | 1.5x | 0.14 / 2.96 / 1.90 | 20.9x | 1.6x |
| rwlock_l04_w100 | 2.47 / 2.64 / 2.73 | 1.1x | 1.0x | 2.48 / 9.90 / 2.76 | 4.0x | 3.6x | 1.33 / 9.43 / 2.80 | 7.1x | 3.4x |
| rwlock_l16_w100 | 0.84 / 0.85 / 1.50 | 1.0x | 0.6x | 0.83 / 8.80 / 1.52 | 10.6x | 5.8x | 0.55 / 9.19 / 1.50 | 16.7x | 6.1x |
| rwlock_l64_w100 | 0.22 / 0.23 / 0.46 | 1.0x | 0.5x | 0.23 / 4.72 / 0.51 | 20.4x | 9.3x | 0.17 / 4.59 / 0.50 | 26.9x | 9.1x |
| rwlock_l16_w20 | 2.33 / 2.36 / 2.26 | 1.0x | 1.0x | 2.31 / 3.03 / 2.56 | 1.3x | 1.2x | 1.48 / 2.92 / 2.53 | 2.0x | 1.2x |
| rwsem_l04_w100 | 2.66 / 4.37 / 2.75 | 1.6x | 1.6x | 2.69 / 4.68 / 2.53 | 1.7x | 1.8x | 1.77 / 4.61 / 2.76 | 2.6x | 1.7x |
| rwsem_l16_w100 | 0.84 / 4.11 / 2.68 | 4.9x | 1.5x | 0.84 / 4.37 / 2.65 | 5.2x | 1.6x | 0.53 / 4.33 / 2.56 | 8.1x | 1.7x |
| rwsem_l64_w100 | 0.23 / 3.06 / 2.05 | 13.4x | 1.5x | 0.23 / 3.14 / 2.03 | 13.9x | 1.6x | 0.15 / 2.98 / 1.91 | 20.1x | 1.6x |
| rwsem_l16_w20 | 1.95 / 3.34 / 2.81 | 1.7x | 1.2x | 2.03 / 5.17 / 5.70 | 2.5x | 0.9x | 1.08 / 4.88 / 4.34 | 4.5x | 1.1x |

* **spin**: kd 1.3-30x Native, rising with the list length and the worker
  count (l64 at 60: 4.69 against 0.16); over TCLock 1.5-2.6x from 32
  workers. At 8 workers TCLock leads for l04 and l16 (0.7-0.9x): kd
  delegates only part of the sections there (34 % and 75 %), its queue is
  not deep enough often enough for the entry rule (6 waiters, 3 samples).
* **mutex**: 1.6-21x Native, 1.5-1.7x TCLock at 8-60 workers.
* **rwlock writers only**: 4-27x Native and 3.4-9.3x TCLock from 32
  workers; at 8 workers kd does not delegate (the writers' rule asks for a
  hot lock) and runs as Native, where TCLock gives 1.5-2x on l16/l64.
* **rwsem writers only**: 1.6-20x Native, 1.5-1.8x TCLock.
* **20 % writes**: rwlock 1.0-2.0x Native, 1.2x TCLock; rwsem 1.7-4.5x
  Native, against TCLock 1.2x at 8, 0.9x at 32, 1.1x at 60. Readers are not
  delegated; a session serves the writers between them (2-32 sections).
* Below 8 workers kd does not delegate and runs at Native's rate (the
  entry thresholds), as it should.

Every delegated sample: share of the write sections delegated, handbacks
and sections per session in `data/nl1-kd-counts.md` (0 handbacks in every
point; 1 500-4 090 sections per session from 32 workers for the writer
profiles).

One round, single runs: differences under 10 % are within the spread of
such runs.
