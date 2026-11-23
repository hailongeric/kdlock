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
