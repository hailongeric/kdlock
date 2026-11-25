# Why kd is ahead of TCLock in nano, why some applications gain and others do not (2026-11-25, 60 CPUs)

User request (2026-11-25): analyse the nano benchmark and SQLite, Apache,
LevelDB and FxMark: why the nano benchmark beats TCLock, why some
applications gain and others do not; improve what delegation can reach;
look for further real applications. Host A at 2.8 GHz; kernels kdall41
(the preliminary confirmed version) and its native twin kdnat22.

## 1. Nano: kd against TCLock and Native

### 1.1 What the rates say

Time per operation at saturation (1 / rate, from `../nano-list-20261124-60cpu/`
nl2, ns): with N workers queued behind one lock, this is the time the lock
spends per critical section, handover included.

| profile | 32 workers: Native / kd / TCLock | 60 workers: Native / kd / TCLock |
|---|---|---|
| spin, list of 2 / 4 / 8 nodes | 198-369-649 / 144-166-163 / 234-241-250 | 287-515-952 / 104-108-104 / 257-267-274 |
| mutex, 2 / 4 / 8 nodes | 305-420-719 / 211-214-211 / 338-357-366 | 490-613-1020 / 220-223-225 / 345-361-370 |
| rwlock writers, 2 / 4 / 8 | 315-405-685 / 107-117-103 / 317-353-472 | 515-746-1099 / 107-112-105 / 325-355-467 |
| rwsem writers, 2 / 4 / 8 | 328-376-671 / 212-213-214 / 345-360-373 | 562-581-917 / 215-216-220 / 350-365-364 |

* **Native pays for the data:** its time grows by about 75 ns per list node
  on one socket (32 workers) and 110 ns per node across the sockets (60):
  each holder pulls every node line from the previous holder's cache, one
  dependent miss after another.
* **Both combining locks keep the data:** kd's and TCLock's times hardly
  depend on the list length (kd 104-108 ns for 2 to 8 nodes, TCLock
  257-274): the combiner walks the list in its own cache. What separates
  them is a constant, the **handover cost per section**: about 105 ns for
  kd against 260 ns for TCLock (spinlock), 220 against 360 (mutex).

### 1.2 Where TCLock's extra 150 ns per section go

Both run the waiter's section on the combiner on the waiter's own stack;
they differ in who moves the waiter's context and when.

* **TCLock** (`tclock_backend/spin/{combiner,unlock,trampoline}.inc`,
  WWJUMP on, batch 1024): the waiter pushed its six callee-saved registers
  on its own stack and stored `rsp` in its queue node. To run it the
  combiner reads the next node pointer, then that node's `rsp`, switches to
  it and pops the six registers and the return address from the waiter's
  stack, then returns into the waiter's caller, whose frame (the caller-saved
  registers the compiler spilled) is on that stack too. At the unlock it
  writes its own `rsp` into the node of the waiter it ran (a line that
  waiter is polling), reads the following node and jumps again. Each of
  these loads depends on the one before and sits in another CPU's cache: two
  to four remote misses in a row per section, on the combiner's critical
  path.
* **kd** (`kernel/kd_core.c` `kd_session`, ARCHITECTURE 4.2-4.4): the waiter
  saves its continuation into a 4-line packet and pushes it and its stack
  top to the shared cache level itself (`CLDEMOTE`). While section *n* runs,
  the combiner already requests node *n+1* and its packet (prefetches that
  do not wait), so their transfer overlaps a section. The end of a section
  is one store (`state = RESUME`) that nothing waits for, and the waiter
  restores its own registers on its own CPU (`kd_finish_resume`), off the
  combiner's path. kd_core.c records the measurement that led there: with
  the dependent loads (node, then packet, then stack pointer) the session
  stalled on two remote misses before every section, "most of kd_session's
  time".

So both combiners keep the protected data; TCLock serialises the context
transfer on the combiner, kd overlaps it and leaves the restore to the
waiter.

### 1.3 Where TCLock or Native are ahead

* **8 workers, spin with 4-8 nodes and rwlock writers** (TCLock 1.1-1.5x
  kd): kd enters delegation only after 3 samples in a row with 6 waiters
  queued (the entry rule; below it the lock runs the native algorithm). At 8
  workers the queue is often shorter: kd delegated 56-59 % of the spin
  sections and none of the rwlock writers' (`data/p1.jsonl`). TCLock combines
  whenever there is a successor.
* **rcuht rwsem/rwlock with readers** (1 % and 20 % writes, kd 0.9-1.3x
  TCLock): kd does not delegate readers; TCLock's AQS reader admission is as
  good as kd's.
* **rcuht mutex and rwsem with writes only, 8-32 workers** (kd 0.5-0.7x
  Native, TCLock 0.4x): a 50-ns section with no work between operations.
  Native lets the releasing thread take the lock again while the data is in
  its cache (least/most operations per worker 0.31 for the mutex); kd and
  TCLock are fair (0.93-0.99) and pay a handover per section.

### 1.4 Hardware counters: not usable in this VM

`nano_pmu.sh` (p1) counted cycles and cross-core loads system-wide per point
(`data/p1.jsonl`). The counts are not trustworthy: for spin-waiting runs the
cycles seen by the guest are 6-55 % of the CPUs' time (spinning vCPUs leave
the guest on pause-loop exits and their counters stop), so per-operation
values vary by orders of magnitude between neighbouring points. They are
kept as data, not used for conclusions; the profiles of p1 (`data/prof/`)
show only that the waiters wait (85-99 % of the samples).

## 2. Applications: why some gain and others do not

At 60 workers, from the rounds named in the last column (kdall39/41 and
their native twins, one run per point unless noted):

| application | what native waits for at 60 (share of cycles) | kd off / native | kd on / native | kd on / off | delegated per point, sections per session | source |
|---|---|---|---|---|---|---|
| SQLite, N reader processes | the file's lock list, spinlock `flc_lock` in `posix_lock_inode()` (fcntl), 97 % | 1.00 | **3.35** | **3.36** | 15 M, 39-118; 0 handbacks | `../realapps-20261124-60cpu/` q1, 2 rounds |
| FxMark MRDM (tmpfs) | the shared directory's `i_rwsem`, write side, in `path_openat()`, 83 % on the OSQ + 13 % `kvm_vcpu_is_preempted` | 0.90 | **1.41** | **1.57** | 50 M, 3 900; 257 handbacks | `../trend-20261124-60cpu/` |
| FxMark MWRM (tmpfs) | the rename mutex in `__start_renaming()`, 84 % OSQ + 13 % | 1.25 | 1.27 | 1.01 | 2.3 M, 275 | same |
| Apache, one process | none dominant: copies 5.5 %, TLB shootdowns 6 %, one spinlock 3.5 %, `mmap_lock` 2.5 % | 1.30 | 1.24 | 0.96 | 80 k, 7 | same |
| LevelDB readrandom | none dominant: a third of the CPUs idle (LevelDB's own mutex, threads asleep in futex), TLB shootdowns 3.6 %, `mmap_lock` 2-4 % | 1.03 | 1.03 | 1.00 | 0.2 M, 2 | same |

Delegation pays when three things hold together:

1. **One lock serialises the workload and its queue stays deep.** SQLite,
   MRDM, lock1, the shared UDP socket and futex hash buckets: native spends
   83-97 % of all cycles waiting for one lock, because each handover moves
   the lock word and the protected lines to the next CPU (across the
   sockets from 48 workers, 110 ns per line). A combiner keeps those lines
   and runs hundreds to thousands of sections per session.
2. **The protected data is shared, not each waiter's own.** SQLite's lock
   list and MRDM's directory are the same lines for every section; moving
   the sections to them saves a transfer per section. A rename (MWRM)
   works mostly on the renaming process's own file and directory entries:
   the combiner has to fetch those lines from the waiter instead, so it
   saves little; MWRM delegates whole since kdall38 and gains nothing over
   kd off (0.94-0.96 on one node, 1.00-1.05 across). Its 1.25x over native
   comes from kd's plain mutex path (waiters do not spin on the OSQ and ask
   whether the owner's vCPU runs).
3. **The section can run in the copy.** User copies that may fault (fio),
   TLB invalidation (munmap of touched memory in LevelDB and Apache), and
   code paths the image has not learned end the copy and hand the section
   back. Apache's and LevelDB's delegated sessions are 2-7 sections long:
   delegation then costs its packet transfer and session setup without
   batching, hence 0.96-1.00 of kd off. Their gain over native (Apache 1.24)
   is from the plain rwsem paths of kd off (`mmap_lock` eras and writer
   stealing), not from delegation.

Apache and LevelDB are not bound by a kernel lock at all at 60 workers;
no lock implementation can make them scale much further.

## 3. Further applications screened (kdall41: kd off, two learning passes, kd on; `newapps.sh`, `newapps2.sh`, `na2_on.sh`)

| application | 8 / 16 / 32 / 48 / 60 workers, kd off | kd on / off at 32-60 | what limits it (kd off profile at 60) | delegated |
|---|---|---|---|---|
| PostgreSQL 17, pgbench `-C -S` (a new backend process per transaction), native | 3.2 k / 5.8 k / 5.8 k / 5.8 k / 5.6 k tps | - | the postmaster forks every backend; page faults and exit, 0.6 % in spinlocks | - |
| MariaDB, sysbench with a new connection per transaction | - | - | sysbench 1.0.20 has no `--reconnect` (the points have no value) | - |
| `xargs -P N -n 4 sha256sum` over small files of /usr | 9.9 k / 9.9 k / 10.1 k / 10.0 k / 9.6 k files/s | 0.96-0.97 | xargs forks every process itself; page faults, exec | 0 |
| ripgrep 15, N threads over /usr/share, /usr/include, /usr/lib | 3.2 / 5.2 / 5.2 / 5.0 / 5.7 GB/s | 1.05-1.26 (noisy) | copies 15 %, page cache; spinlocks 3 % | 0-13 k |
| Caddy 2.6 (Go), keep-alive, 1 KiB file | 130 k / 188 k / 241 k / 248 k / 196 k req/s | 0.95-1.00 | wrk and Caddy share the CPUs; page wait-queue lock 4 %, other spinlocks 4 % | 2-76 k, 3-4 per session |
| Caddy, a new connection per request | 59 k / 51 k / 42 k / 41 k / 41 k | 1.01-1.03 | the client's port search (`__inet_hash_connect` 7 %) and bind-hash locks | 1-14 k |
| FxMark MWCM (create, private directories) | 400 k / 409 k / 388 k / 382 k / 369 k | 0.99-1.01 | the 1 M-inode tmpfs fills within the run; no shared lock | 0 (misses) |
| FxMark MWUM (unlink in one shared directory) | 666 k / 643 k / 596 k / 594 k / 553 k | 0.77-1.01 | the directory's `i_rwsem`, write side: 93 % waiting (`kd_rw_era_wait`, `kd_wait_sleepable`) | 0: every section handed back on a learning miss (maple tree, fsnotify, slab sheaves), the site switched off |
| FxMark DWOM (one shared file, private pages) | 2.3 M / 2.2 M / 2.2 M / 2.1 M / 2.2 M | 0.98-1.04 | does not fall; its sections are user copies (hb_user) | 0 |
| FxMark MRPM (path lookups) | 8.1 M / 15.8 M / 30.0 M / 38.8 M / 45.0 M | 0.99-1.01 | scales (RCU path walk) | 0 |

Only MWUM is bound by one delegable lock, and its image had not converged
after two short learning passes; it is retried with longer learning on
kdall42 (section 4). The others are not bound by a kernel lock, or by
one that the copy cannot run.

Note: the first screening (`newapps.sh` n1, kdnat22) ran FxMark MWCM on an
unbounded tmpfs, which filled the guest's 24 GiB with inodes and ran it out
of memory (OOM kills of sshd and systemd; VM restarted). `newapps2.sh`
bounds the tmpfs to 4 GiB and 1 M inodes and unmounts with a retry.

## 4. SQLite: what still limits delegation, and the change

### 4.1 Where the readers wait (kdall41, `sq_dive.sh` d1, `sq_ab2.sh` q2)

* kd off at 60 processes, perf call graphs (`data/q2-off60*.txt`): 96.6 %
  of all cycles wait in the spinlock slow path under `fcntl()`, in four
  calls per query of equal weight (SQLite takes and drops a shared lock on
  the PENDING byte and the SHARED range for every read transaction). The
  graph names `fcntl_setlk` as the caller: the unwinder skips the entry
  stub's frame; the site that waits and delegates is
  `posix_lock_inode+0xa5` (the daemon's only file-lock site, 0 handbacks).
  No other lock matters; the dentry sites the daemon was asked for in s1
  came from the other servers of that run.
* With delegation, the lock keeps falling back to plain mode: 22-38 k
  entries into delegation mode per 11-s point at 32-60 processes, against
  2-24 k exits by a session. A spinlock's mode is its holder's lock byte;
  whenever the queue drains, the lock is plain again, and the next
  contended stretch needs three deep samples in a row (one sample per 128
  queueings of a CPU) before it delegates again.
* NUMA order inside a session is essential here: `kd_numa=0` drops 48 and
  60 processes to 180-185 k (d1).
* The ksample profiler itself costs SQLite with delegation a third of its
  rate (263 k at 60 during a profile, about 400 k without): profiles of
  this case are only indicative.

### 4.2 Entry rule A/B (q2, kdall41, in one boot, two rounds in alternating order)

Queries per second, both rounds, and the ratio of the means to base:

| config | 16 | 32 | 48 | 60 |
|---|---|---|---|---|
| base (depth 6, 3 samples) | 381 k / 379 k (1.00) | 292 k / 292 k (1.00) | 238 k / 240 k (1.00) | 361 k / 352 k (1.00) |
| depth 6, first sample | 398 k / 388 k (1.04) | 340 k / 329 k (1.15) | 321 k / 309 k (1.32) | 351 k / 398 k (1.05) |
| depth 4, 3 samples | 375 k / 361 k (0.97) | 281 k / 292 k (0.98) | 238 k / 240 k (1.00) | 288 k / 372 k (0.93) |
| depth 4, first sample | 398 k / 391 k (1.04) | 341 k / 331 k (1.15) | 313 k / 326 k (1.34) | 357 k / 401 k (1.06) |

The streak is what costs, not the depth: entering on the first deep sample
doubles the sections delegated at 32-48 (base 2.7-5.2 M per point, first
sample 5.1-9.9 M), with 0 handbacks, `hb_region` 0 and `done_in_region` 0,
per-CPU lock bytes 0 of 64 before and after.

### 4.3 The change (kdall42, commit 22282c80)

`kd_deleg_rehot` (ms, default 10): a lock that is still hot (it entered
delegation and has not had `kd_deleg_streak` shallow samples in a row
since) and had a deep sample within that time re-enters delegation on its
first deep sample. The streak keeps guarding locks that are deep only once
in a while; a lock that was delegating a moment ago skips it.
