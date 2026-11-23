# Final round for the paper tables (2026-11-21)

Every candidate at 1, 2, 4, 6, 8, 12, 16, 24, 32, 40, 48, 56, 60 and 64
workers, two runs per point, on the native twin `kdnat21` and on `kdall27`
without and with the daemon. `kdall27` is the committed kd state (`kdall26`)
built with `CONFIG_KDLOCK_STATS=n`: the user asked for a round without any
counting or profiling. VM `kdclaude` (64 vCPUs on two nodes of 32, host A at
2.7 GHz). Native: `virt_spin_lock_key` 0 (`data/checks.txt`).

**Read section 3 before using the delegated columns.** One per-CPU lock
byte was found set after the first two delegated passes. The "kd on" column
of the tables is therefore from two more delegated passes (`fr3`, `fr4`,
another boot of `kdall27`, the same daemon state) in which the bytes were
read after every benchmark and stayed at 0 of 64; the first two passes are
kept as `on-first` in the CSV and agree with them (section 3).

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
* "kd on" is the mean of `fr3` and `fr4` (`on_recheck.sh`), `on-first` in
  the CSV the mean of the delegated `fr1` and `fr2`; native and kd off are
  `fr1` and `fr2`. kd off and kd on are therefore from two boots of the
  same kernel.

Apache in its default configuration is one point without a worker count
(listed as 0 workers in the raw file, not in the tables): native 148.5 k and
152.4 k req/s, kd off 191.3 k and 196.1 k (1.29), the first delegated passes
175.4 k and 177.7 k (1.17), the checked ones 163.0 k and 158.8 k (1.07).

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
  follow from it.
* **The delegated passes again, with a check after every step**
  (`on_recheck.sh fr3 fr4`, `data/recheck-bytes.txt`): a fresh boot of
  `kdall27`, the daemon state of the round, 33 steps: `obj_stock` and
  `memcg_stock` 0 of 64 after every one, 0 complaints, 0 fatal signals.
  These two passes are the "kd on" column. Against the first two passes,
  over the 379 points: median ratio 1.004, 10th and 90th percentile 0.95
  and 1.07. Outside that: `sng-sockfd` at 24-64 workers 1.26-1.31 times the
  first passes, Apache 0.94 (one process) and 0.91 (default configuration),
  fd-abuse 0.94, unlink1 1.2 at 40-64.
* **A scan on `kdall26`** (counters on, fresh state, two learning passes and
  most of one pass; `region_scan.sh`, `data/scan-kdall26.txt`): 2.9 G
  delegated sections, `hb_region` 5862, `done_in_region` 0, the bytes at 0
  of 64 after every step. From the second learning pass's `fsdir` to the
  measured pass's `perfb` the steps did not run (a daemon that had not
  stopped in time made them refuse to start), so the scan is not complete.
* What is known about the cause: the only exits flagged `KD_X_REGION` that
  the daemon logs of the round show are two `wrmsr` instructions,
  `lapic_next_deadline+0x24` (2852 reports) and `x2apic_send_IPI+0x50`
  (200): a frontier deep below a region, after which the origin finishes
  the region on its own CPU. Whether one of them is below the `obj_stock`
  region when the byte is left is not shown yet; the reports are limited by
  a budget and say nothing about misses. The kernel now reports every
  handback taken with a region open (`KD_X_OPEN`, not built into a kernel
  yet). **The set byte is a defect that is not fixed: it happened once in
  about 3.5 hours of delegated running and not in the 3.2 hours of the
  checked passes or the 1.5 hours of the scan.**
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

### 3a. The cause, found on 2026-11-22 (work on a fix stopped by the user)

A soak on `kdall29` (`kdall26` plus the report of every handback taken with
a region open, with the executor's CPU and the time; `region_scan.sh` with
a byte sample every 3 s; `data/soak-kdall29*.txt`): two learning passes and
most of one measured pass, 3.6 G delegated sections, `hb_region` 7686. In
the `vms2` step (one file read at random through mmap) the `obj_stock` byte
of CPU 31 is set in every sample from 07:20:29 on. The daemon's log has one
line for that CPU at 07:20:24:

    site __filemap_add_folio+0x181: handback with a region open at
    drain_obj_stock+0x21c, exit 0x20004 (KD_X_MISS_IND), preempt count +1

and, once, `miss ind at drain_obj_stock+0x21c -> obj_cgroup_release+0x0`.
`drain_obj_stock+0x21c` is the call of the percpu_ref release function
after the last reference of the cached object cgroup went (a dying memory
cgroup: the tests run in ssh session scopes). The target had never been
seen, so the image had no code for it and the section went back to its
origin with the `obj_stock` region (a `local_trylock`: preempt count +1)
open. The origin finishes the region on its own CPU and clears its own
byte; the executor's stays set. While it is set nothing else enters that
CPU's stock, so no data is damaged; the stock of that CPU is unusable until
a full drain runs there.

This is the limit the translator's settings name: an indirect call inside a
per-CPU region whose target is unknown is not an exit of the region
(`pcpu_ind_exits` False), and exits below the region's own function are
left in the copy (`pcpu_near_depth` 0). It needs a dying cgroup's last
object reference to be dropped by a delegated section: twice in about 20
hours of delegated running. Ways to close it, none implemented: make such
regions' starts frontiers (every section that frees an accounted object
then goes back: the gains of mmap1 or epoll ctl with the daemon go); seed
the known release functions as targets (closes this path only); or repair
after the handback (note the registered per-CPU lock bytes before a
section, and when one is set at a handback with a region open clear it on
that CPU after an RCU grace period, when the origin has left the region).

## 4. What the numbers say

Spread between the two runs of a point: median 1.0% native, 1.3% off, 1.2%
on; 90th percentile 6%, 11%, 8%.

Ahead of native with the daemon, at 32 / 48 / 64 workers:

| case | 32 | 48 | 64 | note |
|---|---|---|---|---|
| vm-scalability small-allocs | 1.44 | 1.93 | 2.68 | off 1.08 / 1.30 / 1.34 |
| epoll ctl (`pbe-ctl`) | 1.45 | 2.30 | 2.41 | from 8 workers 1.4 |
| unix fd passing (`sng-sockfd`) | 1.91 | 2.05 | 2.05 | 0.87-0.91 at 6-8 workers; the first passes 1.45-1.61 |
| will-it-scale brk1 | 1.64 | 1.88 | 1.83 | 1.4-1.6 from 6 workers |
| will-it-scale mmap1 | 1.29 | 1.86 | 1.95 | off is higher at 48-64 (1.94 / 2.12) |
| open2 | 1.04 | 1.72 | 1.94 | across the nodes only |
| fallocate1 | 1.00 | 1.75 | 1.89 | across the nodes only |
| mmap-pread-rand-mt | 1.96 | 1.65 | 1.71 | off 1.0 |
| fs_mark, one tmpfs directory | 1.64 | 1.69 | 1.84 | off 1.2 |
| will-it-scale mmap2 | 1.10 | 1.51 | 1.63 | off is higher at 40-64 (1.74 / 1.99) |
| unixbench execl | 1.05 | 1.36 | 1.57 | 0.90-0.95 at 4-24 workers |
| stress-ng netlink-task | 1.44 | 1.51 | 1.55 | the same without the daemon |
| stress-ng shm | 1.36 | 1.38 | 1.53 | |
| stress-ng fd-abuse | 1.30 | 1.31 | 1.31 | |
| unlink1 | 0.98 | 1.25 | 1.28 | off 1.09 / 1.60 / 1.68 |
| Apache, one process | 1.16 | 1.20 | 1.19 | off 1.29-1.31 |
| FxMark MWRM | 1.06 | 1.21 | 1.24 | the same without the daemon |

At parity: lock1, page_fault1-3, Metis, Psearchy, LevelDB (0.96-1.15), fio
on one file (0.95-1.22 with, 0.90-1.20 without the daemon).

Where delegation costs against kd off (on/off, `data/final-matrix.md`):

* **unlink1: 0.76-0.80 at 40-64 workers** (off 1.47-1.68 of native, on
  1.18-1.28; the first passes 1.02-1.03, on/off 0.62-0.70). In the paper
  round it was 1.45 with the daemon.
* mmap2 0.82-0.93 and mmap1 0.92-0.96 at 48-64 workers (the plain write
  path across the nodes is ahead of the delegated one there; the AMD round
  `../../R282-Z93-0/kd-amd-20261121/` shows the same, larger).
* Apache with one process 0.90-0.95 at every worker count (0.96-0.98 in
  the first passes, which ran in the boot of kd off); execl 0.89-0.93 at
  12-24; `sng-sockfd` 0.87-0.92 at 6-8; FxMark MRDM 0.84 at 40 (0.87-0.93
  of native at 40-60, known from the grid of 2026-11-19); fio on one file
  0.80-1.12 without a pattern.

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

1. The `obj_stock` byte (section 3): a kernel with the `KD_X_OPEN` report,
   to see every exit taken with a region open; then either the two `wrmsr`
   run in the copy (they act on the executor's timer and APIC, which is what
   the region's code prepared) or the region's start becomes a frontier
   once such a handback is reported.
2. unlink1 with the daemon; mmap1 and mmap2 at 40-64 workers with the
   daemon below without.

## 6. lock1 and FxMark with their lock users allowed (2026-11-22)

In the tables above lock1, MRDM and MWRM show nothing from the daemon
because nothing was delegated: the locks they contend on are taken in
functions no allow list had. The refused requests of the delegated grid
pass (`fr3`) name them: `fcntl_setlk+0x3a9` (lock1 with threads:
`files->file_lock`, the check for a racing close() after the POSIX lock was
taken; 45112 request events), `find_positive_dentry+0x28` (MRDM: the shared
directory's `d_lock` during readdir in `fs/libfs.c`; 37073; a profile at 48
workers has 98% of the CPU time in that lock's slow path) and
`__start_renaming+0x5b` (MWRM; 7547). A request event stands for 4096
contended acquisitions in delegation mode.

`bench/allow/grid.txt` allows the three. `grid_extra.sh`, one fresh boot of
`kdall29` (counters on), the converged state of the scan plus two learning
passes, two runs per point (`data/gx-runs.txt`, `data/gx-checks.txt`):

| case | workers | kd off | kd on | on/off | delegated | handback | on/native* |
|---|---|---|---|---|---|---|---|
| lock1 | 8 / 16 / 32 | 9.64 M / 10.4 M / 10.6 M | 10.1 M / 10.5 M / 10.4 M | 1.04 / 1.01 / 0.98 | 14 / 37 / 74 | 4 / 32 / 64 | 1.00 / 1.02 / 1.02 |
| lock1 | 48 | 6.64 M | 18.7 M | **2.82** | 224 M | 94 | 3.39 |
| lock1 | 64 | 6.36 M | 19.1 M | **3.01** | 229 M | 112 | 3.12 |
| MRDM | 8 / 16 / 32 | 6.85 M / 4.54 M / 4.37 M | 7.29 M / 4.44 M / 4.60 M | 1.06 / 0.98 / 1.05 | 6.2 M each | 1317 / 786 / 1094 | 1.05 / 1.05 / 1.07 |
| MRDM | 48 | 3.38 M | 4.83 M | **1.43** | 103 M | 1201 | 1.42 |
| MRDM | 64 | 2.89 M | 4.03 M | **1.40** | 87 M | 1180 | 1.34 |
| MWRM | 8-64 | 363 k - 317 k | 357 k - 312 k | 0.98-0.99 | 4 - 2.0 M | 1592-2290 | 1.05-1.25 |

\* against the native means of section 2 (`kdnat21`, another boot and
`kdall27`'s twin): an indication, not a matched comparison.

* Within one node (8-32 workers) the spinlocks do not enter delegation mode
  (`kd_deleg_numa`), so on equals off; across the nodes lock1 runs 3 times
  and MRDM 1.4 times as fast as without the daemon.
* MWRM: its site delegates up to 2 M sections per point at 48-64 workers
  and the rate does not move.
* Checks: the per-CPU lock bytes 0 of 64 after every pass, `hb_region` 65
  in all, `done_in_region` 0, no kernel complaint. The correctness suites
  (`run_corr.py`, locktorture, mm_stress) have not been run with these
  three sites delegated.

## 7. No allow list, and the stricter delegation rule (2026-11-22)

User requests of 2026-11-22: every lock user allowed by default with a deny
list for what cannot be delegated or hands back too much (`kd_daemon.py`
`--deny`, automatic entries), and delegation only after the queue was found
deep several samples in a row (`kd_deleg_streak`, also for rwsem and rwlock
writers, which before offered at any contention). Kernel `kdall30`.

**Runs.** `allow_all.sh` in one boot: kd off (`aa0`), two learning passes
and one measured pass with no allow list (`al1`, `al2`, `aa2`; state
`kds_all.json`), then the allow lists from a copy of that state (`aa1`);
`rule_sweep.sh` after it in the same boot. 8-64 workers, one run per point.
Tables: `data/aa-tables.md` (`aa_tables.py`); checks `data/aa-checks.txt`,
`data/sweep.txt`. A first attempt of this round is not used: the first
version of the automatic deny list counted switch-offs of images that were
still waiting for their rebuild and denied mmap, munmap, brk and epoll ctl
in the first seconds; a second attempt ran twice at once (a late ssh
command and its retry, both passing the start guard) and the guest ran out
of memory (stacked tmpfs mounts of two FxMark runs; serial log kept on A,
`~/vm/kdall30-oom-panic-serial-20261122.log`). The drivers now use
`mkdir` guards.

**Thresholds** (sweep, on/off at 4-64 workers, allow lists): the sleepable
depth decides mmap1 at 8-32 workers (1.20-1.21 with 2 or 3 waiters,
0.95-0.97 with 4 or 6); mmap2 needs 4 or less; the spin depth (4-6) and the
streak (1 or 3) change nothing measurable on mmap1, mmap2, brk1, lock1,
epoll ctl and small-allocs. Defaults now: `kd_deleg_enter` 6,
`kd_deleg_enter_sleep` 3, `kd_deleg_streak` 3 (before 5, 3, 1, and writers
unconditional). The trial itself ran with 6, 6, 3, which is why mmap1 and
mmap2 show no gain below 48 workers there.

**No allow list against the allow lists** (on/off, same boot): mostly the
same numbers; 55 sites got images instead of about 37, among them slab,
page allocator, list_lru, `dput`, `do_exit`, `dup_mmap`, `do_mprotect_pkey`.
Lower without the list: Psearchy at 64 workers 0.89 (0.98), mmap2 at 48-64
0.83-0.84 (0.90-0.92); higher: brk1 at 8-16 (1.49-1.80 against 1.38-1.49).
The automatic deny list took out, for a minute or more at a time,
`genl_rcv_msg`, `filename_unlinkat`, `__vm_munmap`, `__start_renaming`,
`path_openat`, `shmem_file_write_iter` (complete images switched off three
times in a row); nothing was denied for good.

**Not safe to switch on by default.**

* `done_in_region` 91756 after the passes without an allow list (0 with the
  lists before): a section of the `list_lru` walk
  (`__list_lru_walk_one`, a site only "everything" has) completes inside a
  region at `shadow_lru_isolate+0x91`, preempt count +2, interrupts off.
  The isolate callback drops and retakes locks around its work, which the
  copy completes with the region of the executor still raised. Not looked
  at further.
* The `obj_stock` byte (section 3a) again, CPU 30, in the `vms2` step of
  the pass with the allow lists: the daemon line for that CPU 30 s before
  is the same exit, `drain_obj_stock+0x21c` (`obj_cgroup_release`), site
  `__filemap_add_folio`. A second, independent catch of the same cause.
* No kernel complaint in the whole boot.

## 8. The obj_stock byte repaired (kdall31, 2026-11-23)

`kd_lockbyte_repair()` in `kernel/kd_core.c`: `kd_exec_one()` notes which
watched per-CPU lock bytes (`obj_stock`, `memcg_stock`, found by name at
boot) were clear before a section; at a handback with a region open
(`KD_X_OPEN`) the ones the section set go into the packet (`repair`,
`repair_cpu`, in the padding before `roots[]`); the origin, about to finish
the region with preemption off, starts an RCU grace period; after it a work
item on the executor's CPU clears the byte with preemption off, where no
holder can be inside the region. Counter `pcpu_repair`, and a rate-limited
"kdlock: cleared ..." line. Limits: only the listed locks; a non-try
`local_lock()` of the same lock on that CPU before the repair (memcontrol's
drain work) still assumes the region free, as without the repair.

Checks on `kdall31` (`k31_check.sh`, `data/k31-correctness.txt`):
locktorture, `run_corr` plain and delegated 240 points each with 0 failed,
test-ww_mutex (the same "stress_inorder_work failed with -35" line as every
earlier check), mm_stress 16/32/64, 0 kernel complaints.

Reproduction (`repair_check.sh`, `data/repair-check.txt`): the daemon kept
from learning `obj_cgroup_release` (`--skip-target`, a test option) so that
`drain_obj_stock`'s call of it always hands back inside the region; four
loops making and removing memory cgroups on all 64 CPUs; the file read
through mmap at 32/64/64 workers, six times. 1.28 G sections delegated,
`hb_region` 11873; **9 bytes left set and cleared** (CPUs 28, 58, 29, 40, 48
...), the per-CPU lock bytes 0 of 64 after every run, no kernel complaint.
