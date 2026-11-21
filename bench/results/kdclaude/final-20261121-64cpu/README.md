# Final round for the paper tables (2026-11-21)

Every candidate at 1, 2, 4, 6, 8, 12, 16, 24, 32, 40, 48, 56, 60 and 64
workers, two runs per point, on the native twin `kdnat21` and on `kdall27`
without and with the daemon. `kdall27` is the committed kd state (`kdall26`)
built with `CONFIG_KDLOCK_STATS=n`: the user asked for a round without any
counting or profiling. VM `kdclaude` (64 vCPUs on two nodes of 32, host A at
2.7 GHz). Native: `virt_spin_lock_key` 0 (`data/checks.txt`).

**Read section 3 before using the delegated columns: one per-CPU lock byte
was found set after the delegated passes.**

## 1. What ran

* `chain_final.sh` (cloud host): build `kdall27`, boot `kdnat21`,
  `final_native.sh` (rounds `fr1`, `fr2`), boot `kdall27`, `final_kd.sh`:
  rounds `fr1`, `fr2` without the daemon, a fresh daemon state, two learning
  passes (`learn.sh`: 8, 32 and 60 workers, 30 s points, fs_mark ten times),
  rounds `fr1`, `fr2` with the daemon. One boot per kernel; native and kd
  are therefore from different boots and kernels (matched twins).
* `round.sh MODE TAG` is one round: `app_grid.sh` (will-it-scale, FxMark
  MWRM and MRDM, Metis, Psearchy, Apache with one process), `ivm_apps.sh`
  (LevelDB, 8 GB database, the IntervalVM configuration) and `cases.sh` (the
  paper cases). `set.sh` has the parameters: will-it-scale 6 s, FxMark 10 s,
  Apache 8 s, paper cases 6 s, LevelDB 20 s per point; Psearchy and Metis are
  fixed work. One allow list (`api torture mm lkp paper`) and one daemon
  state for all of them.
* Timeline in `data/progress.txt`: native 09:26-12:45, kd off 12:46-16:02,
  learning to 17:12, kd on to 20:19.

## 2. Tables

* `data/final-tables.md`: per case one table with both native runs, the
  means of native, kd off and kd on, and the ratios (`final_tables.py`).
* `data/final-runs.csv`: every single run (case, unit, workers, mode, run1,
  run2).
* `data/final-matrix.md`: the three ratio matrices (on/native, off/native,
  on/off; `final_matrix.py`).
* Raw: `data/grid-runs.txt`, `data/ldb-runs.txt`, `data/screen.txt`. The
  counter columns behind `|` are all 0 on `kdall27` (no counters).

`apache default` has no values in any mode (the default configuration was
not started in this round) and is left out of the matrices.

## 3. Checks, and what went wrong

* **`obj_stock`: the lock byte of CPU 51 is set after the delegated passes**
  (`data/checks.txt`; six more readings a second apart on the idle guest
  show the same), `memcg_stock` 0 of 64. That is the failure of
  TRANSLATOR.md 3a: a section left a per-CPU region on another CPU than the
  one that opened it. It is not known which pass or workload did it: the
  bytes were read only at the end, and `kdall27` has no `hb_region` or
  `done_in_region` counters. The daemon logs of the round contain no
  "completed inside a region" report. The earlier rounds on `kdall24` and
  `kdall26`, with the same cases but one allow list per group and five
  worker counts, ended with 0 of 64. From the moment the byte was set, CPU
  51 charges memcg objects without its stock (the trylock fails), so the
  rates after it are slightly low on that CPU; nothing else is known to
  follow from it. **The delegated columns are rates of a run in which this
  happened; it has to be found and fixed, and the columns confirmed, before
  they are published.**
* Kernel log: no BUG, lockup or hung task in either boot. One WARN in the kd
  boot at 6217 s (kd off, no image loaded yet):
  `drm_atomic_helper_wait_for_vblanks` from the fbdev damage worker, the
  emulated display missing a vblank under load.
* Benchmark complaints and fatal signals: 0 in every pass
  (`data/checks.txt`).
* No delegated or handback counters exist for this round (compiled out).
  That sections ran delegated is shown only indirectly, by on/off above 1;
  the counters for the same cases are in
  `../paper-apps-20261120-64cpu/` and `../plain-20261119-64cpu/` (section
  12, `kdall24`).

## 4. What the numbers say

Spread between the two runs of a point: median 1.0% native, 1.3% off, 1.2%
on; 90th percentile 6%, 11%, 8%.

Ahead of native with the daemon, at 32 / 48 / 64 workers:

| case | 32 | 48 | 64 | note |
|---|---|---|---|---|
| vm-scalability small-allocs | 1.34 | 1.87 | 2.64 | off 1.08 / 1.30 / 1.34 |
| epoll ctl (`pbe-ctl`) | 1.44 | 2.30 | 2.41 | from 8 workers 1.4 |
| will-it-scale brk1 | 1.68 | 2.23 | 1.86 | 1.5 from 6 workers |
| will-it-scale mmap1 | 1.28 | 1.86 | 1.96 | off is higher at 48-64 (1.94 / 2.12) |
| open2 | 1.04 | 1.73 | 1.86 | across the nodes only |
| fallocate1 | 0.96 | 1.64 | 1.79 | across the nodes only |
| mmap-pread-rand-mt | 1.81 | 1.80 | 1.70 | off 1.0 |
| fs_mark, one tmpfs directory | 1.62 | 1.75 | 1.71 | off 1.2 |
| unix fd passing (`sng-sockfd`) | 1.45 | 1.59 | 1.61 | 0.80-0.85 at 6-12 workers |
| will-it-scale mmap2 | 1.09 | 1.50 | 1.61 | off is higher at 40-64 (1.74 / 1.99) |
| unixbench execl | 1.04 | 1.35 | 1.57 | 0.89-0.94 at 4-24 workers |
| stress-ng netlink-task | 1.46 | 1.50 | 1.51 | the same without the daemon |
| stress-ng fd-abuse | 1.47 | 1.47 | 1.47 | |
| stress-ng shm | 1.29 | 1.35 | 1.47 | |
| Apache, one process | 1.25 | 1.26 | 1.26 | off 1.29-1.31 |
| FxMark MWRM | 1.05 | 1.19 | 1.22 | the same without the daemon |

At parity: lock1, page_fault1-3, Metis, Psearchy, LevelDB (1.00-1.14), fio
on one file (0.90-1.21 with, 1.01-1.20 without the daemon).

Where delegation costs against kd off (on/off, `data/final-matrix.md`):

* **unlink1: 0.62-0.70 at 40-64 workers** (off 1.47-1.68 of native, on
  1.02-1.03). In the paper round it was 1.45 with the daemon.
* mmap2 0.81-0.93 and mmap1 0.91-0.97 at 40-64 workers (the plain write
  path across the nodes is ahead of the delegated one there).
* fio on one file 0.81-0.94 at 8-56 workers; `sng-sockfd` 0.81-0.86 at 6-12;
  execl 0.88-0.92 at 12-24; FxMark MRDM 0.85 at 40 (0.88-0.90 of native at
  40-60, known from the grid of 2026-11-19); Apache 0.96-0.98.

Points that do not repeat (single runs in the CSV):

* small-allocs without the daemon at 40-64 workers: 3.1 M in the first run,
  2.2 M in the second (1.5 and 1.05 of native); with the daemon both runs
  agree.
* epoll wait (`pbe-wait`): run to run 30-60% apart at 1-12 workers in both kd
  modes; its ratios below 16 workers mean nothing.
* brk1: native at 2 workers 0.95 M and 1.50 M; off at 16 workers 0.71 M and
  1.06 M; on at 2 workers 1.00 M and 1.61 M.
* One worker: unlink1 0.90 off and 0.76 on, fd-abuse 0.79 off and 0.86 on of
  native; the other cases are at 0.95-1.05 at one worker.

## 5. Open

1. The `obj_stock` byte (section 3): repeat the delegated passes on
   `kdall26` (counters on), reading the bytes and `hb_region` after every
   group, to find the workload and the site.
2. unlink1 with the daemon; mmap1 and mmap2 at 40-64 workers with the
   daemon below without.
