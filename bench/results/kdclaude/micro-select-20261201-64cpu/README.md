# Micro benchmarks for the paper: the pool, the selection rule and the selected set (2026-12-01)

The user's request (2026-12-01): describe the paper's micro benchmarks.
They come from the real-API tests and the lkp-tests suites (will-it-scale
and the others). Not every test case can be in the paper. The paper must
not say that it kept the cases on which kdlock does well; it states a
property of the workload with a threshold, and every test case above the
threshold is measured and reported. The applications chosen before stay
in the paper's application section and are not part of this set.

The rule here is the one the selection actually used, and every case it
selects is reported (section 5), including the ones where kd is at or
below native.

Kernels: `kdnat26` (native twin, `CONFIG_PARAVIRT_SPINLOCKS=y` with
`nopvspin`, so the queued spinlock: `virt_spin_lock_key` 0) and `kdall44`
(every lock a kdlock; the kd source of kdnat26: `kd_prefetch`,
`kd_deleg_sticky_depth`, `kd_batch` 1024; built in this round, `out3`).

## 1. The pool

| suite | where from | test cases |
|---|---|---|
| real API | `bench/api_stress.c`: one kernel lock object each, through its system calls, every result checked (setfd: `files_struct.file_lock`; ofd: a file's OFD lock list, `flc_lock`; pipe: `pipe->mutex`; seek: `f_pos_lock`; xattr: a tmpfs inode's xattr lock) | 5 |
| will-it-scale, threads and processes | lkp-tests | 59 + 60 |
| stress-ng | lkp-tests (its stressors, lkp's options `--verify --metrics`) | 234 |
| vm-scalability | lkp-tests | 20 |
| perf bench (epoll wait/ctl, futex hash/lock-pi/requeue/wake, sched messaging) | lkp-tests | 9 |
| hackbench (pipe/socket, process/thread) | lkp-tests | 4 |
| UnixBench (execl, spawn, shell8, pipe, context1, syscall, fstime) | lkp-tests | 7 |
| ebizzy, tlbflush | lkp-tests | 2 |
| **all** | | **400** |

Not in the pool: lkp-tests' application-level benchmarks (filebench, fio,
dbench, fs_mark, AIM7, blogbench, pgbench, redis, memcached, netperf,
sysbench, kbuild, schbench) and the applications measured for the paper
before (SQLite, Apache, LevelDB, FxMark, Exim, rsync, the log follower,
overlayfs copy-up, the container start storm). The groups and their
command lines are the lkp round's (`../lkp-macro-20261119-64cpu/`),
`screen.sh` here adds the group `api`.

## 2. The rule: CPU lock share at 64 workers on the native kernel

Every test case runs on kdnat26 at 16 and 64 workers (threads or
processes), 6 s per point. At 64 workers `perf record -a -F 499` samples
3 s of the run (flat profile, no call graphs). The **CPU lock share** is
the share of all CPU time of the machine (64 CPUs x 3 s x 499 Hz) whose
samples are in kernel lock acquisition: the slow paths of spinlocks and
rwlocks (`native_queued_spin_lock_slowpath`, `queued_{read,write}_lock_slowpath`,
`_raw_*_lock*`) and the optimistic spinning of mutexes and rwsems
(`osq_lock`, `mutex_spin_on_owner`, `rwsem_spin_on_owner`,
`rwsem_optimistic_spin`, the `__mutex_lock`/`rwsem_down_*_slowpath`
bodies, and `kvm_vcpu_is_preempted`, which that spinning calls in every
iteration of its wait loop in this guest). `sel.py` computes it from the
profiles (`pass.py`'s symbol set of the lkp round plus the vCPU check).

Selected: **every test case with a CPU lock share of at least 50%**, i.e.
whose CPU time goes mostly to waiting for kernel locks.

Why this measure:

* A lock implementation can only change the time a workload spends
  acquiring locks; with a small share no lock can make a large difference.
* It is taken on the stock kernel, from the workload alone, before kd runs.
* It is the share of the whole machine's time, not of busy time: a few
  stress-ng stressors leave most CPUs idle in the profile window
  (sng-touch busy 15%, sng-mmapfork and sng-affinity about 0%), where a
  share of busy samples (94%, 63%, 56%) says nothing about the machine.
* Its limit: a waiter that sleeps adds no samples, so a workload whose
  contention is mainly in blocking waits is not selected even when it is
  lock-bound (the lkp round's "sleep" rule caught those; it is not used
  here).

The threshold 50% was chosen for its meaning (more than half of the CPU
time), not from kd's results; section 4 shows what other thresholds give.

## 3. Native screening (u1, kdnat26, `u1_native.sh`)

400 test cases, 800 points, 05:30-07:43; 13 cases have no value at 64
workers on this kernel (as in the lkp round: malloc1/2 and others).
No kernel complaint; three fatal signals, all `stress-ng-rseq` SIGSEGV,
which that stressor raises itself. `data/u1-all.md` (every case),
`data/u1-cand20.md` (lock share of busy time at least 20%).

| suite | with a value at 64 | CPU lock share >= 20% | >= 50% | >= 80% |
|---|---|---|---|---|
| real API | 5 | 5 | 5 | 4 |
| will-it-scale, threads | 58 | 25 | 25 | 25 |
| will-it-scale, processes | 58 | 18 | 12 | 12 |
| stress-ng | 225 | 79 | 57 | 29 |
| vm-scalability | 19 | 6 | 5 | 3 |
| perf bench epoll | 2 | 2 | 2 | 2 |
| perf bench futex, sched | 7 | 0 | 0 | 0 |
| hackbench | 4 | 0 | 0 | 0 |
| UnixBench | 7 | 1 | 1 | 0 |
| ebizzy, tlbflush | 2 | 0 | 0 | 0 |
| **all** | **387** | **136** | **107** | **75** |

The perf bench futex cases, hackbench and the rest of UnixBench spend their
time elsewhere (futex hash buckets are taken briefly; the scheduler and
pipes dominate) or sleep.

## 4. kd at 64 workers (u2, kdall44, `u2_kd.sh`)

The 153 cases with a lock share of busy time of at least 20%, at 64
workers, 6 s, no profile: kd off (no daemon), two learning passes of 10 s,
kd on (one daemon, allow lists api torture mm lkp paper grid net fs ctr).
One run per point and the native value from u1 (another kernel and boot,
taken with the profile running): a screening. `data/u2-sel.md`.

| CPU lock share >= | cases | kd on/native >= 1.1 | 0.95-1.1 | < 0.95 | geomean | median |
|---|---|---|---|---|---|---|
| 20% | 136 | 63 | 54 | 19 | 1.22 | 1.09 |
| 30% | 127 | 63 | 48 | 16 | 1.24 | 1.10 |
| 40% | 118 | 62 | 42 | 14 | 1.27 | 1.11 |
| **50%** | **107** | **57** | **40** | **10** | **1.29** | **1.12** |
| 60% | 97 | 56 | 34 | 7 | 1.32 | 1.23 |
| 70% | 86 | 54 | 25 | 7 | 1.36 | 1.31 |
| 80% | 75 | 48 | 20 | 7 | 1.35 | 1.31 |
| 90% | 46 | 29 | 11 | 6 | 1.32 | 1.31 |

The selected 107 by suite (kd on / native, geomean, range; kd off / native
geomean):

| suite | cases | on/native | range | >= 1.1 | < 0.95 | off/native |
|---|---|---|---|---|---|---|
| real API | 5 | 2.04 | 1.23-3.26 | 5 | 0 | 1.53 |
| will-it-scale, threads | 25 | 1.58 | 0.95-3.15 | 21 | 0 | 1.24 |
| will-it-scale, processes | 12 | 1.23 | 0.91-1.83 | 6 | 2 | 1.23 |
| stress-ng | 57 | 1.12 | 0.58-2.02 | 22 | 8 | 1.11 |
| vm-scalability | 5 | 1.51 | 1.03-2.77 | 4 | 0 | 1.12 |
| perf bench epoll | 2 | 1.57 | 1.03-2.39 | 1 | 0 | 1.18 |
| UnixBench (execl) | 1 | 1.05 | | 0 | 0 | 1.08 |
| **all** | **107** | **1.29** | | 57 | 10 | 1.17 |

Below 0.95 at 64 workers: sng-dir 0.58, sng-epollmany 0.66, sng-rename
0.78, sng-dentry 0.83, sng-open 0.84, sng-link 0.89, wisp-mmap1 0.91,
sng-copy-file 0.92, wisp-mmap2 0.92, sng-sockdiag 0.94.

Checks: per-CPU lock bytes 0 of 64 after every group, `done_in_region` 0,
`hb_region` 24770 over the whole boot, no kernel complaint; one fatal
signal (SIGSYS in stress-ng seccomp, the stressor's own race, lkp round
6.4).

What u2 showed about the method, used for the curves:

* **Learning was too short for the mmap lock.** With two 10 s passes the
  mm sites still handed back every section in the measured pass
  (wis-mmap1: 0 delegated, 2671 handed back; wis-brk2: 208 and 677; the
  lkp round found that they need about a minute of contended load).
  Their rates in u2 are kd's plain paths (wis-mmap1 1.98 of native). The
  curves (`u3b_kd.sh`) learn for two 30 s passes per case, as the lkp
  round did.
* **One run per point scatters.** Over the 66 cases with (almost) nothing
  delegated, kd on / kd off in the same boot ranges from 0.69 (sng-chown)
  to 1.56 (sng-chmod), median 0.99; the stress-ng stressors scatter most.
* **Delegation loses to kd's own plain path** in some cases (kd on / kd
  off): wis-unlink1 0.59 and wisp-unlink1 0.61 (directory rwsem, sleeping
  sections), sng-epollmany 0.58, api-pipe 0.74 (sections copy user
  memory), sng-open 0.75; the unlink, pwrite and writeseek cases gain more
  from kd's plain rwsem path (1.4-1.7 of native) than from delegation.
* **dcache stressors lose without any delegation**: sng-dir 0.54 / 0.58
  (off / on), sng-dentry 0.83 / 0.83, sng-rename 0.80 / 0.78, sng-link
  0.90 / 0.89, with 0 sections delegated. Lockref's cmpxchg path is on in
  both kernels (`CONFIG_ARCH_USE_CMPXCHG_LOCKREF`, kd provides
  `arch_spin_value_unlocked`). Not explained yet; the curves will show
  whether it holds without the native profile.

## 5. kd curves: the kd-on pass hung (2026-12-01 18:31, kdall44)

`u3b_kd.sh` with the changed daemon (`ac959c33`) and the seeded state
(u2's knowledge plus the converged mmap1 state of
`../metis-20261201-64cpu` section 9): kd off at 1-64 workers (535 points,
14:46-17:00), two learning passes (17:00-18:25), kd on from 18:25. The
pass stopped after `wis-mmap2` at 1 thread (18:30); at 23:06 the guest
had load 29, `ps` blocked, and soft lockups on several CPUs. Evidence in
`data/hang/` (kernel log `dmesg-full.txt`, every CPU's NMI backtrace
`sysrq-l.txt`, the measured pass's daemon log `kdd-u3.log.gz`,
`region-reports.txt`, `region-by-pass.txt`, `sites.txt`). Then forced
reboot (sysrq b).

What the CPUs did (`sysrq-l.txt`; 55 of 63 idle):

* **CPU 0**: timer softirq, `run_timer_softirq` -> `_raw_spin_lock_irq`
  (its own timer base) -> `kd_q_lock_plain`, spinning with interrupts off.
* **CPU 1**: an exec, `setup_arg_pages` -> `vma_expand` -> `commit_merge`
  -> maple tree store -> `kvfree_call_rcu` -> `_raw_spin_lock` (its own
  per-CPU kfree_rcu lock, `krc_this_cpu_lock()`, interrupts off) ->
  `kd_q_lock_plain`, spinning.
* CPUs 8, 20, 22, 37, 46: waiting in `smp_call_function_many_cond()` for
  TLB flush IPIs that CPUs 0 and 1 do not answer (CPU 8 is the daemon,
  publishing an image: `set_memory_rox()` -> `flush_tlb_kernel_range()`);
  CPU 58 in `multi_cpu_stop()`. No CPU runs the holder of either lock.

What led there: sections handed back **with a per-CPU region open**
(`hb_region`; the daemon's "handback with a region open" reports): 9 127,
10 473 and 9 466 reports in the two learning passes and the measured pass,
and the boot's `hb_region` counter went from 2 793 to 28 206 during
`wis-mmap1` at 64 threads, the point before the hang. Nearly all at
`__mod_timer+0x1d4` (the read of `timer_bases`, a denied per-CPU
variable), preempt count +2, interrupts off: the section is inside
`kvfree_call_rcu()` holding the executor's `krcp->lock` and a timer base
lock when the monitor work's timer is armed. Sites (`sites.txt`):
`__do_sys_brk`, `vma_prepare`, `__vm_munmap`, `vm_mmap_pgoff`,
`filename_unlinkat`, `do_epoll_ctl` (sleepable class) and
`do_send_sig_info` (at `x2apic_send_IPI`, preempt +1, interrupts on). The
two locks the CPUs spin on are of exactly these kinds. TRANSLATOR.md
(denied per-CPU variables) already noted that `mod_timer()` and
`hrtimer_start_range_ns()` in sections hand back with a raw spinlock held,
about 7 000 times per pass; with the mm sites now learned (fewer misses,
more of their sections reach `kvfree_call_rcu()` in the copy) it is about
10 000 per pass, and here one of them ended in a lock that no running task
holds. The exact chain is not established: a resumed origin releases what
the copy took (kd's unlock is a store, independent of the CPU), and an
offered sleepable waiter spins pinned until its section is resumed
(`KD_SLEEPABLE_SLOW`, `kd_finish_resume()`).

The kd-on pass of the curves is therefore not usable; kd off (535 points)
and native are.

## 6. Lock time including sleeping waits (u4, kdnat26, `u4_lockwait.sh`)

The CPU lock share (section 2) counts spinning only: a task asleep on a
lock adds no samples, and cases that ran before the profile window had
none (hackbench, perf bench futex wake and requeue, sched messaging). u4
measures each case's whole run at 64 workers: spinning from a flat perf
profile started before the run (cycles, NMI-driven, so it also sees
spinning with interrupts off, which a bpftrace profile probe attributes to
the instruction that turns them on again), and the time tasks spend off
the CPU between their first `contention_begin` and their
`contention_end` (`lockwait.bt`; tracepoints without arguments, the guest
kernels have no BTF; `sched_switch` and `finish_task_switch*`).

lock time share = (spinning CPU time + time asleep in lock waits) /
(64 workers x the run's wall time), capped at 100%.

| suite | with a value | >= 20% | >= 50% | >= 80% |
|---|---|---|---|---|
| real API | 5 | 5 | 5 | 5 |
| will-it-scale, threads | 58 | 28 | 28 | 25 |
| will-it-scale, processes | 58 | 19 | 14 | 12 |
| stress-ng | 225 | 109 | 83 | 57 |
| vm-scalability | 19 | 12 | 6 | 2 |
| perf bench epoll | 2 | 2 | 2 | 2 |
| perf bench futex, sched | 7 | 0 | 0 | 0 |
| hackbench | 4 | 1 | 0 | 0 |
| UnixBench | 7 | 3 | 2 | 1 |
| ebizzy, tlbflush | 2 | 0 | 0 | 0 |
| **all** | **387** | **179** | **140** | **104** |

At 50%: 140 cases (`data/u4-ids50.txt`, `data/u4-all.md`), 104 of the 107
of section 2 and 36 more: the page fault cases of will-it-scale
(page_fault1-3: 45-65% of the thread time asleep in lock waits),
`wisp-brk1/2`, and stress-ng stressors that sleep on locks (msg, shm-sysv,
acct, race-sched, set, mmaptorture, ramfs, fd-fork, ...). Out: sng-chdir,
sng-open and vms-lru-file-mmap-read-rand, whose whole run (setup included)
is less lock-bound than its middle.

Limit of this measure: the time asleep is summed over every task, and some
stressors run far more tasks than 64 workers. For 10 cases it exceeds the
denominator (sng-unshare 204x, ub-shell8 13x, sng-madvise 5.3x, sng-clone
3.8x, sng-filerace 2.5x, sng-mmapfork, sng-cpu-sched, sng-seccomp,
sng-pipeherd, sng-vma 1.0-1.7x) and is capped; whether those are limited by
lock waits or merely have many waiting tasks is not decided by it.

## 7. The fix: every exit inside a per-CPU region makes its start a frontier (rc1)

The user's choice (2026-12-02) of the conservative fix for section 5:
translator `pcpu_near_depth` null and `pcpu_ind_exits` true (commit
`b624c2bd`, TRANSLATOR.md section 3a): no section is handed back with a
per-CPU region open any more. `rc_check.sh` rc1 on kdall44 (fresh boot,
the seeded state, the same allow lists): the cases whose sections had been
handed back with a region open, 64 workers, kd off, two learning passes
of 10 s, kd on (`data/rc1.txt`):

| case | kd on / kd off | sections delegated | handed back (all frontiers) | hb_region |
|---|---|---|---|---|
| wis-mmap1 | 0.96 | 1.49 M | 817 | 0 |
| wis-signal1 | 0.88 | 6.03 M | 1 600 | 0 |
| wis-brk1 | 0.96 | 565 | 321 | 0 |
| wis-mmap2 | 0.99 | 74 | 984 | 0 |
| wis-unlink1 | 0.99 | 595 | 923 | 0 |
| pbe-ctl (epoll ctl) | 1.01 | 448 | 1 229 | 0 |

No region-open report in any of the three passes (they had been 9 000-10 000
per pass), `hb_region` 0, per-CPU lock bytes 0 of 64. Each image now has
about 1 000 per-CPU frontiers. As expected from the policy's first trial,
the brk, mmap2, unlink and epoll ctl sites hardly delegate any more; mmap1
and signal1 still delegate, without a gain (signal1 0.88 of kd off).

## 8. Curves of the 107 cases (CPU lock share >= 50%)

Native: kdnat26, fresh boot (u3, 10:08-11:42 on 2026-12-01). kd off:
kdall44, fresh boot (u3, 14:46-17:00). kd on: kdall44, fresh boot (u3c,
02:56-06:34 on 2026-12-02): the daemon of `ac959c33`, the translator of
`b624c2bd` (every per-CPU region exit a frontier), the seeded state, two
learning passes of 30 s per case at 64 workers, allow lists api torture mm
lkp paper grid net fs ctr. 1, 8, 16, 32, 64 workers, 6 s, one run per
point, no profile. kd against native is across kernels and boots; kd off
and kd on are the same kernel, in two boots. Tables: `data/u3c-curves.md`
(`curves.py data/... --on-tag u3c`; points `data/u3-curves-screen.txt`).

Geometric means of kd on / native (kd off / native in brackets):

| suite | cases | 1 | 8 | 16 | 32 | 64 | >= 1.1x at 64 | < 0.95x at 64 |
|---|---|---|---|---|---|---|---|---|
| real API | 5 | 1.00 (1.00) | 1.15 (1.33) | 1.44 (1.45) | 1.44 (1.36) | 1.51 (1.47) | 4 | 0 |
| will-it-scale, threads | 25 | 1.00 (1.00) | 1.09 (1.03) | 1.11 (1.02) | 1.10 (1.04) | 1.52 (1.22) | 19 | 2 |
| will-it-scale, processes | 12 | 1.00 (1.00) | 0.98 (1.04) | 1.03 (1.04) | 0.99 (1.04) | 1.20 (1.18) | 8 | 2 |
| stress-ng | 57 | 1.00 (1.01) | 1.01 (1.04) | 1.05 (1.07) | 1.08 (1.08) | 1.11 (1.08) | 20 | 8 |
| vm-scalability | 5 | 1.07 (1.02) | 1.02 (0.95) | 1.00 (1.07) | 1.12 (1.12) | 1.49 (1.24) | 4 | 0 |
| UnixBench (execl) | 1 | 0.99 (1.00) | 0.98 (0.99) | 0.98 (0.98) | 0.94 (1.07) | 0.90 (1.10) | 0 | 1 |
| perf bench epoll | 2 | 0.86 (0.99) | 0.77 (0.82) | 1.10 (1.04) | 1.08 (1.08) | 1.20 (1.17) | 1 | 0 |
| **all** | **107** | **1.00 (1.01)** | **1.02 (1.04)** | **1.07 (1.07)** | **1.09 (1.08)** | **1.24 (1.15)** | **56** | **13** |

* One worker: 1.00, no cost without contention.
* At 64 workers kd on is 1.24x native over the 107 cases, kd's own plain
  paths 1.15x. Where sections are delegated (46 cases with more than
  100 k sections delegated at 64 workers), kd on is 1.29x kd off.
* Largest at 64 (kd on / native, kd on / kd off): will-it-scale lock1
  3.24 / 2.89, writeseek2 3.09 / 2.14, pwrite2 2.97 / 2.10, brk2 2.89 / 0.99
  (plain path), api setfd 2.85 / 2.76, vm-scalability small-allocs
  2.65 / 1.72, mmap1 2.03 / 1.02 (plain path), stress-ng sockfd 2.02 / 1.90,
  open2 1.97 / 1.75, dup1 1.89 / 1.98, fallocate1 (processes) 1.88 / 1.72.
* Below 0.95x native at 64: wisp-mmap2 0.65 and wisp-mmap1 0.73 (kd's
  plain spinlock at 0.79-0.83 already, `percpu_counter` lock; nothing
  delegated), wis-brk1 0.73 (see below), sng-open 0.72 (16 M sections
  delegated, 0.70 of kd off), sng-umask 0.81, wis-signal1 0.82 (6 M
  delegated in sessions of 1.75 sections, 0.81 of kd off), ub-execl 0.90,
  sng-io 0.90, sng-copy-file 0.91, sng-mknod, sng-handle, sng-ptrace 0.93,
  sng-sigstop 0.94.
* Checks of the kd-on pass: 3.93 G sections delegated, 2.69 M handed back
  (0.07%, nearly all frontiers), `hb_region` 0, `done_in_region` 0, per-CPU
  lock bytes 0 of 64, no kernel complaint; one fatal signal (the kernel
  log was lost with the next boot; the only ones seen before in these
  stressors were stress-ng seccomp's SIGSYS and rseq's SIGSEGV).

Open:

* **brk with kd on, nothing delegated**: wis-brk1 at 32 and 64 workers and
  wis-brk2 at 32 ran at 0.44-0.55 of kd off (382 k, 312 k, 383 k against
  705 k, 730 k, 696 k), with 6-14 sections delegated and the waiters
  queued plainly (`plain` about half of kd off's count); brk2 at 64 was
  level (730 k). In rc1 brk1 at 64 was level once and 0.63 once. Not
  looked at; the lock is in kd-on mode with a published image whose
  sections all hand back at their first per-CPU region.
* sng-open and wis-signal1 lose with delegation (0.70, 0.81 of kd off).
* kd's plain spinlock under the `percpu_counter` lock (wisp-mmap1/2) and
  the futex hash bucket (wis-pthread_mutex1/4: 0.83-0.84 of native in kd
  off).

## 9. For the paper (draft; selection of section 10)

**Micro-benchmarks.** We take micro-benchmarks from two sources. The first
is a set of five system-call tests, each driving one kernel lock object
through its real API and checking every result: the file-descriptor table
lock (`fcntl(F_SETFD)` with `dup`/`close`), the lock list of a file with
open-file-description locks (`F_OFD_GETLK`/`F_OFD_SETLK`), a pipe's mutex
(`write`/`read` of records), a shared file position (`read`/`lseek` on one
descriptor) and the extended-attribute lock of a tmpfs inode
(`getxattr`/`setxattr`). The second is the micro-level part of lkp-tests,
the test framework of the Linux kernel test robot: will-it-scale (thread
and process variants), stress-ng, vm-scalability, perf bench (epoll, futex,
sched messaging), hackbench, UnixBench, ebizzy and tlbflush. Together these
are 400 test cases. lkp-tests' application-level benchmarks (filebench,
fio, dbench, fs_mark and others) are evaluated with the applications in
§X.

**Selection.** A lock implementation can only change the time a workload
spends acquiring locks, and matters most where the lock makes the kernel
collapse. We run every test case on the unmodified Linux 7.0 kernel with 1
to 64 threads (or processes) and, at 64, sample all CPUs with perf (499 Hz,
3 s in the middle of a 6 s run). A test case's *lock share* is the fraction
of the machine's CPU time spent in kernel lock acquisition: the slow paths
of spinlocks and rwlocks and the optimistic spinning of mutexes and rwsems.
We select the test cases that (1) spend at least 90% of their CPU time
acquiring kernel locks and (2) whose throughput with 64 threads is at most
half of their peak, and (3), where several of them contend on the same
kernel lock, keep the one with the highest lock share. Nine test cases
remain, each on a different lock: the file-descriptor table
(will-it-scale dup1), disk quota (fallocate2), a futex hash bucket
(pthread_mutex4), the page cache of a shared file
(vm-scalability mmap-xread-rand-mt), the slab allocator (mremap-xread-rand-mt),
an epoll instance (perf bench epoll ctl), a pipe, a shared file position
(our API tests) and an inode's rwsem (pwrite3). [The lock share does not
count time that waiters spend asleep.]

**Results (for the evaluation).** With one thread kdlock is level with
stock Linux (geometric mean over the nine 1.00). With 64 threads it is
1.58x faster (1.25-2.04x; 1.28x with delegation disabled). On the five
spinlocks the gain comes from delegation (1.25-2.04x, against 0.96-1.21x
without it); on the four sleeping locks from kdlock's own mutex and rwsem
paths (1.25-1.94x). With will-it-scale lock1 and mmap1 added, 1.74x over
eleven test cases (lock1 2.94x, mmap1 2.39x). will-it-scale runs without
address-space randomisation (`setarch -R`, the same layout on both
kernels), three runs per point, median. [Table: section 11.]

## 10. The reduced set: nine cases, one per lock (the user's request, 2026-12-02)

The user asked for about ten cases. The rule, applied to the 400 cases
with the measurements above (nothing re-selected by kd's results):

1. CPU lock share of at least 90% at 64 workers (section 2: almost all
   CPU time in kernel lock acquisition);
2. native throughput at 64 workers at most half of its peak over 1-64
   workers (u3): the lock makes the stock kernel collapse;
3. one case per contended lock: the one with the highest CPU lock share
   (ties: the larger drop from the peak).

1 and 2 leave 16 cases (wis-brk2 is at 89.6%, shown as 90% before); call
chains at 64 workers on kdnat26 (`lockid.sh`, `screen.sh` with PROFG,
`data/lk1/`) name their locks: nine distinct ones.

| lock (from the call chains) | candidates (CPU lock share) | kept |
|---|---|---|
| `files_struct.file_lock` (`alloc_fd`, `file_close_fd`, `fcntl_setlk`) | wis-dup1 98.9%, wis-lock1 97.5% | wis-dup1 |
| quota (`dquot_add_space`) | wis-fallocate2, wisp-fallocate2 96.7% (64/peak 0.493, 0.489) | wisp-fallocate2 |
| futex hash bucket (`futex_wake`, `futex_q_lock`) | wis-pthread_mutex1 95.7%, 3 95.8%, 4 95.8%, 5 94.8% | wis-pthread_mutex4 |
| page cache `i_pages` (`__filemap_add_folio`) | vms-mmap-xread-rand-mt 95.8%, vms-mmap-pread-rand-mt 94.4% | vms-mmap-xread-rand-mt |
| slab allocator (`allocate_slab`) | vms-mremap-xread-rand-mt 96.0% | vms-mremap-xread-rand-mt |
| epoll `ep->mtx` | pbe-ctl 95.2% | pbe-ctl |
| pipe mutex | api-pipe 90.9% | api-pipe |
| `f_pos_lock` (`ksys_read`) | api-seek 91.5% | api-seek |
| inode `i_rwsem` (`shmem_file_write_iter`) | wis-pwrite3 90.1%, wisp-pwrite3 90.2% | wisp-pwrite3 |

kd on / native with the curves of section 8 (one run per point, layouts
randomised; section 11 has the will-it-scale cases again without
randomisation, which the paper uses):

| case | lock | 1 | 8 | 16 | 32 | 64 | kd off 64 | sections delegated at 64 | handed back |
|---|---|---|---|---|---|---|---|---|---|
| wis-dup1 | fd table | 1.00 | 1.06 | 1.07 | 1.28 | 1.89 | 0.96 | 54.2 M | 77 |
| wisp-fallocate2 | quota | 1.01 | 0.85 | 1.06 | 1.12 | 1.85 | 1.01 | 47.4 M | 0 |
| wis-pthread_mutex4 | futex bucket | 1.00 | 1.17 | 0.90 | 1.02 | 1.11 | 0.83 | 38.8 M | 0 |
| vms-mmap-xread-rand-mt | page cache | 0.99 | 1.15 | 1.02 | 1.14 | 1.73 | 0.98 | 81.7 M | 195 k |
| vms-mremap-xread-rand-mt | slab | 1.02 | 1.06 | 1.04 | 1.16 | 1.25 | 1.21 | 82.5 M | 194 k |
| pbe-ctl | epoll mutex | 1.00 | 1.15 | 1.11 | 1.11 | 1.48 | 1.42 | 0 | 0 |
| api-pipe | pipe mutex | 1.00 | 1.10 | 1.29 | 1.29 | 1.25 | 1.68 | 2.25 M | 0 |
| api-seek | f_pos_lock | 1.00 | 2.23 | 2.16 | 1.70 | 1.94 | 1.91 | 12 k | 0 |
| wisp-pwrite3 | inode rwsem | 0.97 | 1.13 | 1.00 | 1.05 | 1.71 | 1.72 | 0 | 0 |
| geomean | | 1.00 | 1.17 | 1.14 | 1.19 | 1.55 | 1.25 | | |

* Spinlocks (fd table, quota, futex bucket, page cache, slab): the gain at
  64 workers comes from delegation.
* Sleeping locks (epoll, pipe, f_pos, inode rwsem): kd's plain mutex and
  rwsem paths; the epoll and inode rwsem sites do not delegate under the
  region policy of section 7, f_pos hardly; the pipe mutex delegates and
  loses against kd off (1.25 against 1.68).

**Added at the user's request (2026-12-02): will-it-scale lock1 and mmap1.**
Neither is selected by the rule: lock1 contends on the file-descriptor
table lock that dup1 already represents (CPU lock share 97.5% against
98.9%), and mmap1's CPU lock share is 85% (native 64/peak 0.30). The paper
has to say why they are added (for example that related work uses them),
not present them as selected.

| case | lock | 1 | 8 | 16 | 32 | 64 | kd off 64 | sections delegated at 64 |
|---|---|---|---|---|---|---|---|---|
| wis-lock1 | fd table (`fcntl_setlk`) | 1.00 | 1.57 | 1.48 | 1.86 | **3.24** | 1.12 | 107.3 M |
| wis-mmap1 | mmap lock | 1.02 | 1.08 | 1.19 | 1.17 | **2.03** | 1.99 | 8 |

With them, 11 cases: geomean kd on / native 1.00, 1.19, 1.17, 1.24, **1.70** at
1, 8, 16, 32, 64 workers (kd off 1.29 at 64). mmap1's gain is kd's plain
rwsem path (its sections do not delegate under the region policy of
section 7).

## 11. The reduced set with will-it-scale measured without randomisation (rm1, 2026-12-02)

`../brk-kdon-20261202-64cpu` found that will-it-scale brk1's rate depends
on the random address-space layout of each run (maple tree spanning stores
in the sections). The will-it-scale cases of the set are measured again
with `setarch -R` (`screen.sh` NORAND), three runs per point
(`rm_curves.sh`): native kdnat26 (08:26-08:50), kd off and kd on kdall44
(08:51-09:50; the seeded state, two 30 s learning passes, the translator
of `b624c2bd`, the daemon of `ac959c33`). The others keep their u3 / u3c
values (one run per point; their rates do not depend on a heap layout).
Table `data/final-tables.md` (`final_tables.py data`): kd on / native,
the median of the runs; the last column is the range of kd on / native
over the three runs at 64 workers.

| case | lock | data | 1 | 8 | 16 | 32 | 64 | kd off 64 | kd on 64, runs |
|---|---|---|---|---|---|---|---|---|---|
| wis-dup1 | fd table | rm1 | 0.99 | 1.02 | 1.10 | 1.28 | **2.04** | 1.01 | 2.04-2.06 |
| wisp-fallocate2 | quota | rm1 | 0.99 | 0.92 | 1.18 | 1.09 | **1.85** | 1.07 | 1.84-1.85 |
| wis-pthread_mutex4 | futex bucket | rm1 | 1.00 | 1.21 | 0.98 | 1.07 | **1.28** | 0.96 | 1.26-1.28 |
| vms-mmap-xread-rand-mt | page cache | u3/u3c | 0.99 | 1.15 | 1.02 | 1.14 | **1.73** | 0.98 | - |
| vms-mremap-xread-rand-mt | slab | u3/u3c | 1.02 | 1.06 | 1.04 | 1.16 | **1.25** | 1.21 | - |
| pbe-ctl | epoll mutex | u3/u3c | 1.00 | 1.15 | 1.11 | 1.11 | **1.48** | 1.42 | - |
| api-pipe | pipe mutex | u3/u3c | 1.00 | 1.10 | 1.29 | 1.29 | **1.25** | 1.68 | - |
| api-seek | f_pos_lock | u3/u3c | 1.00 | 2.23 | 2.16 | 1.70 | **1.94** | 1.91 | - |
| wisp-pwrite3 | inode rwsem | rm1 | 1.00 | 1.03 | 1.03 | 1.03 | **1.69** | 1.70 | 1.66-1.70 |
| wis-lock1 (added) | fd table | rm1 | 0.97 | 1.66 | 1.55 | 1.86 | **2.94** | 1.01 | 2.91-2.96 |
| wis-mmap1 (added) | mmap lock | rm1 | 1.00 | 1.12 | 1.01 | 1.11 | **2.39** | 2.57 | 2.05-2.43 |
| wis-brk1 (extra) | mmap lock | rm1 | 0.96 | 0.99 | 1.63 | 1.03 | **2.00** | 2.12 | 1.31-2.04 |
| wis-brk2 (extra) | mmap lock | rm1 | 0.99 | 1.06 | 0.66 | 1.04 | **1.90** | 1.93 | 1.82-1.90 |
| **geomean, the nine of the rule** | | | 1.00 | 1.17 | 1.17 | 1.19 | 1.58 | 1.28 | |
| **geomean, with lock1 and mmap1** | | | 1.00 | 1.20 | 1.19 | 1.24 | 1.74 | 1.34 | |

* Over the three runs the will-it-scale points are close (dup1 2.04-2.06,
  lock1 2.91-2.96, pthread_mutex4 1.26-1.28); mmap1 2.05-2.43.
* Against section 10: dup1 1.89 -> 2.04, pthread_mutex4 1.11 -> 1.28,
  lock1 3.24 -> 2.94, mmap1 2.03 -> 2.39, the others within 0.02.
* brk1 and brk2 (not in the set): with the layout fixed, 32 workers are
  stable in all three modes, but at 16 and 64 workers kd off and kd on
  still have runs at about 450 k among runs at 700-830 k (brk1 kd off at 16:
  829 k, 501 k, 725 k); native is consistent at each point but at 16
  workers (445 k) below its 32 (660 k). Probably the same maple tree effect
  with the order in which thread stacks and the heap enter the tree; not
  verified.
* Checks of rm1: no kernel complaint, no fatal signal, per-CPU lock bytes
  0 of 64.
