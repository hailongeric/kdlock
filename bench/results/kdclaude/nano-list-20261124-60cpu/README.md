# Nano: linked-list sections, Native / kd / TCLock, four locks (2026-11-24)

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
