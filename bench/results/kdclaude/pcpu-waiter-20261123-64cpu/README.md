# Per-CPU accesses on the waiter's CPU (kd_pcpu_waiter), 2026-11-23: frozen

An experiment asked for by the user on 2026-11-23, parked on the branch
`pcpu-waiter` (archive ref `refs/archive/kdclaude-pcpu-waiter-20261123`);
`master` stays with the executor's per-CPU area and the identity
substitution. The user's decision after the results below: performance
drop too large, too many issues; keep the previous %gs handling and extend
the per-CPU variables it handles instead.

## What the branch does

* Translator (kd_info flag `KD_INFO_PCPU_WAITER`, ABI 6): the `%gs` prefix
  of every copied instruction becomes `%fs`, except accesses of
  `__preempt_count`; no identity substitution, no per-CPU region walk.
* Kernel (`kd_pcpu_waiter`, boot parameter, on in that branch):
  `kd_exec_one()` points the FS base at `per_cpu_offset(origin CPU)` around
  every run of the copy and puts the user value back; the packet carries
  the origin's CPU (`kd_regs.ocpu`); a section is delegated only when the
  waiter's and the combiner's interrupt state are the same; an optional
  handshake (`kd_pin_ack`, node fields `fz_req`/`fz_ack`) in which the
  head asks the waiter to stay and waits for its answer (bound 1 s, for
  errors only); `WARN_ON_ONCE(preemptible())` in `kd_exec_one()`.

## Iterations (VM kdclaude, quick.sh: mmap1, brk1, lock1, epoll ctl,
small-allocs at 8/32/64 workers, one run per point)

| kernel | waiter | result |
|---|---|---|
| kdall32 | interrupts off while pinned, nesting on (runtime switch) | correctness checks clean |
| kdall33 | interrupts untouched, handshake | correctness checks clean (`data/kdall33-correctness.txt`) |
| kdall34 | + same interrupt state rule; preempt count on the origin | checks clean, then 143 "BUG: scheduling while atomic" in brk1/mmap1 (preempt counts 0x00010001, 0x7fffffff, 0): the copy's read-modify-write of the origin's `__preempt_count` from another CPU lost updates against the origin's own interrupts; the boot then hung in `sync` |
| kdall34 | translator keeps `__preempt_count` on the executor | checks clean, no complaint; on/off below (`data/kdall34-w2-runs.txt`) |
| kdall35 | handshake off by default | checks clean (`data/kdall35-correctness.txt`); the short test then hung (soft lockup of the daemon's CPU, RCU stall, "timer wakeup didn't happen ... cpu=27"); no stack traces on the console; serial log on A `~/vm/kdall35-hang-serial-20261123.log`; cause not found |

kdall34 with the preempt count on the executor, kd on / kd off (one
learning pass only, not converged: 0.2 M misses during the measured pass):

| case | 8 | 32 | 64 | master (kdall30, same thresholds) |
|---|---|---|---|---|
| lock1 | 0.96 | 1.03 | 1.25 | about 3.0 at 64 |
| mmap1 | 1.02 | 1.07 | 0.84 | 1.21 / 1.14 / 0.94 |
| brk1 | 1.29 | 1.31 | 0.94 | 1.33 / 1.48 / 1.12 |
| epoll ctl | 1.21 | 1.36 | 1.57 | 1.28 / 1.46 / 1.74 |
| small-allocs | 1.00 | 1.16 | 1.73 | 1.00 / 1.15 / 1.56 |

What the experiment showed:

* With the waiter's interrupts on, its CPU changes its own per-CPU data
  (preempt count, softirq pending, timer bases, stocks taken with
  `local_trylock`) with instructions that are atomic only against itself;
  the copy changing the same data from another CPU loses updates. A `lock`
  prefix on the copy's side does not help: the origin's side is native and
  unlocked, and many of these protocols are load/store sequences.
* With the waiter's interrupts off while its section runs, the redirection
  is sound (NMIs aside) but a waiter that cannot answer an IPI can deadlock
  with the holder of an inner lock that waits for that IPI.

## The per-CPU allow list on master (2026-11-23, after the decision)

Instead: master's %gs handling plus an allow list of per-CPU variables
(translator `pcpu_allow`, docs/TRANSLATOR.md section 3). The list was
chosen from the --gs-report of the eight sites of quick.sh
(`gs_scan.sh`, `data/gs-summary-kdall31-8sites.txt`; the report now also
names the variables reached through `this_cpu_ptr()`).

* `kdall31`, translator only: correctness checks clean
  (`data/kdall31-allowlist-correctness.txt`), per-CPU lock bytes 0 after
  every step, no kernel complaint (`data/w5-checks.txt`).
* One boot, `ab_pcpu.sh a1`: kd off, three learning passes with the list,
  then kd on with the list, without it (`{"pcpu_allow": ["*"]}`), with it
  again (`data/ab-a1-runs.txt`, `data/ab-a1-checks.txt`), on/off:

| case | N | list | no list | list again |
|---|---|---|---|---|
| brk1 | 8 / 32 / 64 | 1.15 / 1.61 / 1.05 | 1.05 / 1.66 / 1.03 | 1.27 / 1.66 / 1.08 |
| lock1 | 8 / 32 / 64 | 0.98 / 0.94 / 3.10 | 0.97 / 0.97 / 2.89 | 0.97 / 0.95 / 2.99 |
| mmap1 | 8 / 32 / 64 | 0.99 / 1.41 / 0.92 | 1.20 / 1.41 / 0.93 | 1.19 / 1.40 / 0.92 |
| epoll ctl | 8 / 32 / 64 | 1.29 / 1.47 / 1.74 | 1.29 / 1.45 / 1.74 | 1.29 / 1.48 / 1.75 |
| small-allocs | 8 / 32 / 64 | 1.00 / 1.22 / 1.74 | 1.00 / 1.21 / 1.73 | 1.00 / 1.19 / 1.76 |

The same within the run-to-run spread. Refused in these images (static):
`runqueues`, `timer_bases`, `hrtimer_bases`, `tick_cpu_sched`,
`sched_change_ctx`, perf contexts, watchdog, printk, `audit_cache`. Taken
at run time: `__mod_timer` (about 7 000 per pass) and
`hrtimer_start_range_ns` (300-1 000), each with a raw spinlock held and
interrupts off (reported as handbacks with a region open; the region is
the timer base lock taken natively, no per-CPU data of the executor is
held). A short first try with only two learning passes had mmap1 at
0.98-0.99: its mmap and munmap images were still missing code (switched
off for misses), not refused variables.

The same day the list became a deny list (`pcpu_deny`, user's choice: more
delegation, no list work for new sites): every per-CPU variable is the
executor's except the denied ones, which are the variables the allow list
had refused. Rebuilt from the state of `ab_pcpu.sh a1` (13 sites), the deny
list refuses the same variables as the allow list did (`runqueues`,
`timer_bases`, `hrtimer_bases`, `tick_cpu_sched`, `sched_change_ctx`,
perf, `irq_work_NMI_resume`, watchdog, `ne_fit_preload_node`,
`cea_exception_stacks`, `nbcon_*`, `audit_cache`) and `kernel_fpu_allowed`.

### Applications with the deny list (`apps_deny.sh d1`, kdall31, one boot)

kd off, two learning passes (16/48/64 workers), kd on; one run per point
(`data/apps-d1-runs.txt`, `data/apps-d1-checks.txt`). on/off and the
sections delegated / handed back during the "on" point:

| case | 8 | 16 | 32 | 48 | 64 |
|---|---|---|---|---|---|
| lock1 | 1.06 | 0.95 | 0.98 | 2.74 (109 M / 0) | 3.06 (113 M / 48) |
| FxMark MRDM | 0.91 | 1.00 | 1.02 | 1.46 (45 M / 1.9 k) | 1.28 (36 M / 1.1 k) |
| FxMark MWRM | 0.99 | 0.99 | 0.99 | 0.98 (0.5 M / 0) | 0.98 (1.3 M / 0) |
| Metis (time) | 1.29 | 0.97 | 1.00 | 0.92 | 0.82 |
| Apache, one process | 1.05 | 0.99 | 0.96 | 0.99 | 0.99 |
| LevelDB ivm | 0.98 | 0.99 | 0.99 | 0.95 | 1.02 |

Apache's default configuration (one point): 0.98. Metis, Apache and
LevelDB delegated nothing (0 to 45 sections per point): their sections
were handed back, mostly at code not yet learned (`ktime_get_coarse_real_
ts64_mg`, `get_cached_acl`, the shmem and ext4 mmap and lookup paths, the
maple tree and vma interval tree) and at the usual frontiers
(`tlb_flush_mmu_tlbonly`, `d_same_name`); the deny list refused only
scheduler and tick variables in reclaim paths (16 static refusals, none
seen at run time). Two short learning passes are not enough for those
images; Metis's losses at 48-64 workers come with the daemon still
rebuilding images during the measurement. Per-CPU lock bytes 0 after
every step, no kernel complaint.

### Guard for origins pinned before the lock call (kdall36)

A spin-class origin that was pinned before calling its lock (preempt
count beyond the entry's own, or interrupts/softirqs off in the caller)
gets `kd_regs.pinned`; the copy's per-CPU accesses of executor data sit
behind a guard that hands the section back for such an origin (the
redirected identity and the preempt count excluded; docs/TRANSLATOR.md
section 3). Correctness checks on kdall36 clean
(`data/kdall36-correctness.txt`). In-boot comparisons
(`guard_ab.sh`, `data/guard-runs.txt`, `data/guard-checks.txt`), on/off:

* g1, guards in every image: no guard fired (the measured sites' callers
  were not pinned), yet epoll ctl was 1.16 / 1.28 / 1.46 with the guards
  against 1.28 / 1.46 / 1.63 without, MRDM at 64 1.20-1.24 against 1.38:
  the guards' own cost (about 230 per image).
* g2, no guards in sleepable-class images, plus the page cache and fs_mark
  cases: epoll ctl 1.29 / 1.47 / 1.72 with, 1.28 / 1.48 / 1.73 without;
  MRDM at 64 1.36 / 1.42 / 1.49 (guard / none / guard); mmap read through
  the page cache 1.80 / 1.74 at 32 / 64 workers with the guard. The guard
  fired 1 500-5 300 times per pass (`hb_pinned`), in `__remove_mapping`,
  `__filemap_add_folio` and `set_current_blocked`. mmap1 and fs_mark
  differ between passes of the same setting (learning still moving,
  1.2 M misses in one pass); per-CPU lock bytes 0 and no kernel complaint
  throughout.
