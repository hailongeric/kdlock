# Contention trend at 1-60 workers, host at 2.8 GHz (2026-11-24, 64 CPUs)

What the user asked (2026-11-24): host CPUs at 2.8 GHz (all 64 busy lowered
the clock at 3.0), a shared-UDP-socket case, spinlock delegation on high
contention alone (no cross-node waiter needed, `kd_deleg_numa` 0), points
at 60 workers instead of 64, and why native falls with more cores and why
delegation does or does not keep it up.

## Setup

* Host A: `scaling_min_freq` = `scaling_max_freq` = 2800000 on all 64 CPUs
  (intel_cpufreq, performance). Sampled under load: 2 800 MHz average
  (minimum 2 772) in the native pass, 2 741 (minimum 2 604) in the kd pass.
* Native: `kdnat21`, own boot (`t1n`). kd: `kdall39` = kdall38 with
  `kd_deleg_numa` 0, one boot (`t1`): kd off, three learning passes at 16
  48 60, kd on (`trend.sh`). One run per point. Allow lists api torture mm
  lkp paper grid **net** (new: `__skb_recv_udp` and the UDP enqueue side).
* New case `udp shared` (`bench/udp_shared.c`, `app_grid.sh udp`): N threads
  of one process on one loopback UDP socket, each sending 16-byte datagrams
  to it and receiving from it; round trips per second, no datagram lost.
* kdall39 correctness checks clean (`data/kdall39-correctness.txt`; run_corr
  plain and delegated 246 points each, 0 failed; the delegated pass now runs
  72.6 M sections, 30.9 M on kdall38, since spinlocks delegate on one node).
  Per-CPU lock bytes 0 after every step; `hb_region` rose from 0 to 28 263
  over the learning and on passes (`data/steps.txt`): with spinlocks
  delegating on one node, more sections are handed back with a per-CPU
  region open (an upper bound of regions that may have moved CPU).

## Results (`data/tables.md`, `tables.py`)

| case | N | native | kd off | kd on | off/nat | on/nat | on/off | delegated | handback | frontier | miss | sections/session |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| apache single | 1 | 1.571e+04 | 1.586e+04 | 1.565e+04 | 1.01 | 1.00 | 0.99 | 0 | 0 | 0 | 0 | - |
| apache single | 8 | 5.099e+04 | 5.707e+04 | 5.493e+04 | 1.12 | 1.08 | 0.96 | 88345 | 39 | 39 | 0 | 5 |
| apache single | 16 | 3.929e+04 | 4.721e+04 | 4.49e+04 | 1.20 | 1.14 | 0.95 | 157334 | 55 | 55 | 0 | 7 |
| apache single | 32 | 3.489e+04 | 4.474e+04 | 4.391e+04 | 1.28 | 1.26 | 0.98 | 52292 | 14 | 14 | 0 | 7 |
| apache single | 48 | 3.367e+04 | 4.354e+04 | 4.204e+04 | 1.29 | 1.25 | 0.97 | 54191 | 24 | 24 | 0 | 7 |
| apache single | 60 | 3.312e+04 | 4.301e+04 | 4.122e+04 | 1.30 | 1.24 | 0.96 | 80544 | 14 | 14 | 0 | 7 |
| fio-randwrite-shared | 1 | 8.811e+05 | 8.903e+05 | 8.732e+05 | 1.01 | 0.99 | 0.98 | 0 | 0 | 0 | 0 | - |
| fio-randwrite-shared | 8 | 8.576e+05 | 1.066e+06 | 8.479e+05 | 1.24 | 0.99 | 0.80 | 0 | 786 | 786 | 0 | 0 |
| fio-randwrite-shared | 16 | 9.181e+05 | 9.44e+05 | 1.049e+06 | 1.03 | 1.14 | 1.11 | 0 | 528 | 528 | 0 | 0 |
| fio-randwrite-shared | 32 | 9.882e+05 | 1.068e+06 | 1.031e+06 | 1.08 | 1.04 | 0.96 | 0 | 280 | 280 | 0 | 0 |
| fio-randwrite-shared | 48 | 8.219e+05 | 9.862e+05 | 9.973e+05 | 1.20 | 1.21 | 1.01 | 0 | 566 | 280 | 286 | 0 |
| fio-randwrite-shared | 60 | 7.951e+05 | 9.938e+05 | 9.407e+05 | 1.25 | 1.18 | 0.95 | 0 | 854 | 854 | 0 | 0 |
| fxmark MRDM | 1 | 4.234e+06 | 4.308e+06 | 4.308e+06 | 1.02 | 1.02 | 1.00 | 0 | 0 | 0 | 0 | - |
| fxmark MRDM | 8 | 6.868e+06 | 7.406e+06 | 7.676e+06 | 1.08 | 1.12 | 1.04 | 26700066 | 212 | 204 | 8 | 3321 |
| fxmark MRDM | 16 | 4.526e+06 | 4.317e+06 | 5.707e+06 | 0.95 | 1.26 | 1.32 | 52372565 | 220 | 204 | 16 | 4039 |
| fxmark MRDM | 32 | 4.308e+06 | 4.367e+06 | 4.664e+06 | 1.01 | 1.08 | 1.07 | 46727373 | 0 | 0 | 0 | 4084 |
| fxmark MRDM | 48 | 3.562e+06 | 3.327e+06 | 4.9e+06 | 0.93 | 1.38 | 1.47 | 52181464 | 377 | 297 | 80 | 3897 |
| fxmark MRDM | 60 | 3.292e+06 | 2.949e+06 | 4.636e+06 | 0.90 | 1.41 | 1.57 | 49548739 | 257 | 227 | 30 | 3933 |
| fxmark MWRM | 1 | 3.016e+05 | 3.06e+05 | 3.036e+05 | 1.01 | 1.01 | 0.99 | 0 | 0 | 0 | 0 | - |
| fxmark MWRM | 8 | 3.524e+05 | 3.739e+05 | 3.508e+05 | 1.06 | 1.00 | 0.94 | 2626591 | 5 | 5 | 0 | 2412 |
| fxmark MWRM | 16 | 3.406e+05 | 3.606e+05 | 3.431e+05 | 1.06 | 1.01 | 0.95 | 2762781 | 6 | 6 | 0 | 3694 |
| fxmark MWRM | 32 | 3.258e+05 | 3.448e+05 | 3.295e+05 | 1.06 | 1.01 | 0.96 | 2657049 | 0 | 0 | 0 | 769 |
| fxmark MWRM | 48 | 2.687e+05 | 3.272e+05 | 3.264e+05 | 1.22 | 1.21 | 1.00 | 2555985 | 150 | 150 | 0 | 84 |
| fxmark MWRM | 60 | 2.587e+05 | 3.246e+05 | 3.287e+05 | 1.25 | 1.27 | 1.01 | 2295340 | 28 | 28 | 0 | 275 |
| leveldb ivm | 1 | 1.804e+04 | 2.012e+04 | 1.977e+04 | 1.11 | 1.10 | 0.98 | 0 | 0 | 0 | 0 | - |
| leveldb ivm | 8 | 9.224e+04 | 1.217e+05 | 1.207e+05 | 1.32 | 1.31 | 0.99 | 93522 | 765 | 765 | 0 | 2 |
| leveldb ivm | 16 | 1.085e+05 | 1.172e+05 | 1.149e+05 | 1.08 | 1.06 | 0.98 | 795557 | 0 | 0 | 0 | 2 |
| leveldb ivm | 32 | 8.342e+04 | 9.308e+04 | 9.265e+04 | 1.12 | 1.11 | 1.00 | 23407 | 0 | 0 | 0 | 2 |
| leveldb ivm | 48 | 5.804e+04 | 5.81e+04 | 5.978e+04 | 1.00 | 1.03 | 1.03 | 165371 | 895 | 895 | 0 | 2 |
| leveldb ivm | 60 | 5.484e+04 | 5.631e+04 | 5.634e+04 | 1.03 | 1.03 | 1.00 | 213857 | 382 | 382 | 0 | 2 |
| udp shared | 1 | 5.73e+05 | 5.67e+05 | 5.721e+05 | 0.99 | 1.00 | 1.01 | 0 | 0 | 0 | 0 | - |
| udp shared | 8 | 1.906e+06 | 1.887e+06 | 1.909e+06 | 0.99 | 1.00 | 1.01 | 0 | 0 | 0 | 0 | - |
| udp shared | 16 | 2.664e+06 | 2.609e+06 | 2.514e+06 | 0.98 | 0.94 | 0.96 | 1843644 | 0 | 0 | 0 | 21 |
| udp shared | 32 | 2.863e+06 | 2.881e+06 | 3.162e+06 | 1.01 | 1.10 | 1.10 | 28431095 | 0 | 0 | 0 | 3916 |
| udp shared | 48 | 1.772e+06 | 1.771e+06 | 3.247e+06 | 1.00 | 1.83 | 1.83 | 29207484 | 0 | 0 | 0 | 1800 |
| udp shared | 60 | 1.721e+06 | 1.693e+06 | 3.132e+06 | 0.98 | 1.82 | 1.85 | 28191815 | 0 | 0 | 0 | 3691 |
| wis brk1 | 1 | 1.083e+06 | 1.079e+06 | 1.06e+06 | 1.00 | 0.98 | 0.98 | 0 | 0 | 0 | 0 | - |
| wis brk1 | 8 | 7.437e+05 | 7.235e+05 | 9.755e+05 | 0.97 | 1.31 | 1.35 | 11793908 | 796 | 796 | 0 | 2520 |
| wis brk1 | 16 | 7.077e+05 | 6.946e+05 | 1.262e+06 | 0.98 | 1.78 | 1.82 | 15216051 | 370 | 370 | 0 | 3378 |
| wis brk1 | 32 | 6.726e+05 | 6.735e+05 | 1.15e+06 | 1.00 | 1.71 | 1.71 | 13793390 | 238 | 238 | 0 | 3286 |
| wis brk1 | 48 | 4.045e+05 | 7.493e+05 | 8.93e+05 | 1.85 | 2.21 | 1.19 | 10777228 | 532 | 532 | 0 | 2932 |
| wis brk1 | 60 | 3.965e+05 | 6.965e+05 | 9.197e+05 | 1.76 | 2.32 | 1.32 | 11167209 | 467 | 467 | 0 | 3107 |
| wis lock1 | 1 | 2.771e+06 | 2.725e+06 | 2.73e+06 | 0.98 | 0.99 | 1.00 | 0 | 0 | 0 | 0 | - |
| wis lock1 | 8 | 9.732e+06 | 9.713e+06 | 1.001e+07 | 1.00 | 1.03 | 1.03 | 8 | 0 | 0 | 0 | 4 |
| wis lock1 | 16 | 1.034e+07 | 1.025e+07 | 1.125e+07 | 0.99 | 1.09 | 1.10 | 21557985 | 4 | 0 | 4 | 160 |
| wis lock1 | 32 | 1.014e+07 | 1.02e+07 | 1.431e+07 | 1.01 | 1.41 | 1.40 | 57794502 | 0 | 0 | 0 | 780 |
| wis lock1 | 48 | 5.547e+06 | 6.383e+06 | 1.799e+07 | 1.15 | 3.24 | 2.82 | 107852524 | 2 | 2 | 0 | 1576 |
| wis lock1 | 60 | 5.736e+06 | 5.756e+06 | 1.863e+07 | 1.00 | 3.25 | 3.24 | 111540593 | 4 | 4 | 0 | 2777 |
| wis mmap1 | 1 | 5.188e+05 | 5.196e+05 | 5.26e+05 | 1.00 | 1.01 | 1.01 | 0 | 0 | 0 | 0 | - |
| wis mmap1 | 8 | 3.076e+05 | 3.201e+05 | 3.796e+05 | 1.04 | 1.23 | 1.19 | 8107904 | 945 | 945 | 0 | 2571 |
| wis mmap1 | 16 | 3.13e+05 | 3.162e+05 | 3.813e+05 | 1.01 | 1.22 | 1.21 | 9143090 | 529 | 529 | 0 | 3108 |
| wis mmap1 | 32 | 2.989e+05 | 3.096e+05 | 3.821e+05 | 1.04 | 1.28 | 1.23 | 9240640 | 395 | 395 | 0 | 3240 |
| wis mmap1 | 48 | 1.744e+05 | 3.402e+05 | 3.228e+05 | 1.95 | 1.85 | 0.95 | 7772094 | 559 | 559 | 0 | 2824 |
| wis mmap1 | 60 | 1.668e+05 | 3.365e+05 | 3.166e+05 | 2.02 | 1.90 | 0.94 | 7667603 | 488 | 488 | 0 | 2978 |
| wis mmap2 | 1 | 4.275e+05 | 4.277e+05 | 4.274e+05 | 1.00 | 1.00 | 1.00 | 0 | 0 | 0 | 0 | - |
| wis mmap2 | 8 | 3.026e+05 | 3.07e+05 | 3.631e+05 | 1.01 | 1.20 | 1.18 | 8710969 | 640 | 640 | 0 | 3069 |
| wis mmap2 | 16 | 3.458e+05 | 3.445e+05 | 3.823e+05 | 1.00 | 1.11 | 1.11 | 9191038 | 244 | 244 | 0 | 3592 |
| wis mmap2 | 32 | 3.532e+05 | 3.581e+05 | 3.836e+05 | 1.01 | 1.09 | 1.07 | 9233874 | 157 | 157 | 0 | 3783 |
| wis mmap2 | 48 | 2.096e+05 | 3.755e+05 | 3.31e+05 | 1.79 | 1.58 | 0.88 | 7977926 | 525 | 525 | 0 | 3132 |
| wis mmap2 | 60 | 2.014e+05 | 3.704e+05 | 3.114e+05 | 1.84 | 1.55 | 0.84 | 7584869 | 491 | 473 | 18 | 3198 |
| apache single | 8 | 0.65 | 0.75 | 0.75 | 1.24 |
| fio-randwrite-shared | 32 | 0.80 | 0.93 | 0.90 | 1.18 |
| fxmark MRDM | 8 | 0.48 | 0.40 | 0.60 | 1.41 |
| fxmark MWRM | 8 | 0.73 | 0.87 | 0.94 | 1.27 |
| leveldb ivm | 16 | 0.51 | 0.46 | 0.47 | 1.03 |
| udp shared | 32 | 0.60 | 0.59 | 0.96 | 1.82 |
| wis brk1 | 1 | 0.37 | 0.65 | 0.73 | 2.32 |
| wis lock1 | 16 | 0.56 | 0.56 | 1.00 | 3.25 |
| wis mmap1 | 1 | 0.32 | 0.65 | 0.60 | 1.90 |
| wis mmap2 | 1 | 0.47 | 0.87 | 0.73 | 1.55 |

How far each falls at 60 workers from its own best point:

| case | native peak at N | native at max N / its peak | off at max N / its peak | on at max N / its peak | on/native at max N |
|---|---|---|---|---|---|
| apache single | 8 | 0.65 | 0.75 | 0.75 | 1.24 |
| fio-randwrite-shared | 32 | 0.80 | 0.93 | 0.90 | 1.18 |
| fxmark MRDM | 8 | 0.48 | 0.40 | 0.60 | 1.41 |
| fxmark MWRM | 8 | 0.73 | 0.87 | 0.94 | 1.27 |
| leveldb ivm | 16 | 0.51 | 0.46 | 0.47 | 1.03 |
| udp shared | 32 | 0.60 | 0.59 | 0.96 | 1.82 |
| wis brk1 | 1 | 0.37 | 0.65 | 0.73 | 2.32 |
| wis lock1 | 16 | 0.56 | 0.56 | 1.00 | 3.25 |
| wis mmap1 | 1 | 0.32 | 0.65 | 0.60 | 1.90 |
| wis mmap2 | 1 | 0.47 | 0.87 | 0.73 | 1.55 |

Native futex (`bench/futex_shared.c`, added later, `kdnat21`, `data/t2-native-futex.txt`):
FUTEX_WAIT with a mismatched value 4.10 M/s at 16, 2.12 M/s at 60 (0.52 of
peak); the futex mutex 9.24 M/s at 16, 6.62 M/s at 60 (0.72).

## Why native falls (profiles at 60 workers, `data/prof/t1n-native-*`, `data/prof2/t2n-native-*`)

| case | the lock | share of all cycles waiting for it |
|---|---|---|
| mmap1, mmap2 | `mm->mmap_lock` write side (`vm_mmap_pgoff`, `__vm_munmap`), rwsem: optimistic spinning on the OSQ | 82 % `osq_lock` + 12-13 % `kvm_vcpu_is_preempted` (the spinners asking whether the owner's vCPU runs) |
| brk1 | `mmap_lock` write side in `__do_sys_brk` | the same, 82 % + 13 % |
| lock1 | `files->file_lock` in `fcntl_setlk`, spinlock | 96 % in the queued-spinlock slow path |
| MRDM | the directory's `i_rwsem` write side in `path_openat` | 83 % OSQ + 13 % |
| MWRM | the rename mutex in `__start_renaming` | 84 % OSQ + 13 % |
| fio | the file's `i_rwsem` write side in `shmem_file_write_iter` | 83 % OSQ + 13 % |
| udp shared | the reader-queue lock in `__skb_recv_udp` (`spin_lock_bh`) | 89-93 % |
| futex | the hash-bucket lock (`futex_q_lock`, `futex_wake`) | 94-97 % |
| LevelDB | none dominant: a third of the CPUs idle (LevelDB's own mutex, threads asleep in futex), TLB-shootdown IPIs (`smp_call_function_many_cond` 3.6 %), `mmap_lock` (2-4 %) | - |
| Apache | none dominant: copies (5.5 %), TLB shootdowns (6 %), page zeroing, a spinlock 3.5 % | - |

Every case but LevelDB and Apache serializes on one lock. Its owner's
critical section is short (well under a microsecond), and above one node
(48, 60 workers) every handover moves the lock word and the protected data
between the two nodes' caches; the waiters burn their CPUs spinning
(rwsem/mutex: the OSQ, and with each spin a check whether the owner's vCPU
runs, 12-13 % of all cycles). So native throughput falls to 0.3-0.6 of its
peak.

## Why kd off and kd on fall or do not

* **kd off already holds up the `mmap_lock` cases**: rwsem *eras* serve one
  node at a time (deleg-analysis README), 1.8-2.0x native at 48-60 for
  mmap1/mmap2/brk1, and the slow path waits instead of spinning on the OSQ.
* **Delegation keeps single-lock cases flat**: the combiner runs the waiters'
  sections back to back with the data in its cache, 1 500-4 000 sections per
  session. lock1 at 60 is 1.00 of its own peak (3.25x native), udp 0.96
  (1.82x), futex wait 3.5 M/s against 2.1 M/s native (1.67x, see the
  user-access results). On one node, which kdall38 left plain, delegation
  now also pays for lock1 (1.10 at 16, 1.40 at 32 over kd off), udp (1.10 at
  32), brk1 (1.35-1.82), mmap1 (1.19-1.23), MRDM (1.04-1.32).
* **Where delegation loses**:
  * mmap1/mmap2 at 48-60: 0.84-0.95 of kd off. The eras keep the work on one
    node natively; delegation's sessions (about 3 000 sections each) bring
    every waiter's VMA and page-table data into the combiner's cache, half
    of it from the other node (a hypothesis: the kd-on profiles of these
    cases are perturbed, below).
  * MWRM on one node: 0.94-0.96. Rename is a long section (dcache lookups,
    `d_move`) whose data belongs to each waiter's own file names; moving
    the execution saves little and adds the session costs (a hypothesis,
    not profiled). At 48-60 it is 1.00-1.01.
  * Apache, LevelDB: no dominant kernel lock. Sections delegated are few
    per session (5-7, 2), so delegation can only be neutral (0.95-1.03).
  * fio: nothing delegated: every section hands back at its user copy
    (`fault_in_iov_iter_readable`, a sleepable fault-in, and the copy into
    the page) under the inode rwsem.
* **The kd-on profiles are not usable for the mm cases.** `perf record -a`
  itself creates events that track mmap, so every `mmap`/`munmap`/`brk`
  section then calls `perf_event_mmap()` and hands back at
  `perf_iterate_sb()` (perf per-CPU state is on the translator's deny
  list); the sites switch off and the profile shows plain mode. This holds
  for the per-benchmark daemon (`t1-on`, `data/prof/`) and for one
  pre-published daemon (`prof60d.sh`, `t2`, `data/prof2/`). The on-mode
  analysis therefore rests on the counters of the measured points. For udp
  and futex the on profiles are valid: 75-91 % of the cycles are waiters
  waiting while one combiner runs everyone's sections.

## Where performance can still be gained

1. **mmap1/mmap2 at 48-60**: combine eras with delegation (delegate only
   within the era's node) instead of choosing one; delegation wins on one
   node (1.19-1.23), eras across nodes.
2. **MWRM on one node**: leave long sleepable sections plain on one node
   (a per-site cost measure in the daemon), keep delegation across nodes.
3. **fio**: the section's user copy is a sleepable fault-in, which only the
   waiter may run; no delegation without changing the write path.
4. **LevelDB, Apache**: the kernel is not their limit (user mutexes, TLB
   shootdowns, copies). LevelDB's mutex goes through futex; futex sections
   with their user word are delegable since kdall40
   (`../useraccess-20261124-60cpu/`).

## Files

| file | content |
|---|---|
| `trend.sh`, `prof60.sh`, `prof60d.sh`, `tables.py` | drivers and tables |
| `data/runs.txt`, `data/tables.md`, `data/steps.txt` | the points, the tables, counters after each step |
| `data/prof/` | 60-worker profiles: `t1n-native-*` (kdnat21), `t1-off-*`, `t1-on-*` (kdall39; on: see above) |
| `data/prof2/` | `t2n-native-*` (kdnat21, with futex), `t2-d-off-*` (kdall40, one pre-published daemon; perturbed by perf for the mm cases) |
| `data/t2-native-futex.txt` | native futex points |
| `data/kdall39-correctness.txt` | the correctness checks |
