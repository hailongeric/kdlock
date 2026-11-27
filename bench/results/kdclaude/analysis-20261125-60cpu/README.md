# Why kd is ahead of TCLock in nano, why some applications gain and others do not (2026-11-25, 60 CPUs)

**Summary.** (1) In nano, kd and TCLock both keep the protected data in
the combiner's cache; kd's handover costs about 105 ns per section against
TCLock's 260 (spinlock), because TCLock's combiner moves each waiter's
context through a chain of dependent remote misses and kd prefetches it a
section ahead. (2) Applications gain when one delegable lock with shared
data serialises them (SQLite 3.2-3.4x native, MRDM 1.4x); MWRM, MWUM,
Apache and LevelDB do not (per-caller data, no dominant lock, or sections
the copy cannot run). (3) kdall42 lets a lock that delegated a moment ago
re-enter delegation on its first deep sample: SQLite +7-23 % at 16-48
processes, lock1 +8-12 % at 16-32, nano spin lists +13-51 % at 8-32
workers (kd now ahead of TCLock at 8 workers too), nothing worse
elsewhere; correctness clean. (4) Of the further applications screened
(PostgreSQL connection storms, xargs, ripgrep, Caddy, FxMark MWCM, MWUM,
DWOM, MRPM) none is bound by a lock that delegation can speed up. (5) Per
handover (section 6), the three locks move about as many cache lines
(kd 17-21, TCLock 23, Native 9-20 per section), but on the lock holder's
critical path Native waits for 3-9 transfers in a row, TCLock for about
2-3, kd for none (everything prefetched a section ahead); 75 ns per
transfer on one socket and 110 ns across predict Native's times within
10 %. (6) Many workers beat one only where the work between operations
(350 ns in the mutex, rwlock and rwsem profiles) runs in parallel and the
serialised part is shorter (section 7). (7) LevelDB: our two
configurations are the TCLocks and IntervalVM workloads; their gains come
from replacing LevelDB's user-space mutex and from range-based
address-space locking, which no kernel lock replacement does (section 8).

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
  kd on kdall41/kdnat22): kd enters delegation only after 3 samples in a
  row with 6 waiters queued (the entry rule; below it the lock runs the
  native algorithm). At 8 workers the queue is often shorter, and drains
  now and then, which returns a spinlock to plain mode: kd delegated
  46-69 % of the spin sections and none of the rwlock writers'
  (`data/p1.jsonl`, `data/nr1.jsonl`). TCLock combines whenever there is a
  successor. With kdall42's quick re-entry kd is ahead at 8 workers too
  (section 5); below 8 workers (4-6) it still does not delegate and
  TCLock leads on the 8-node spin list (0.54-0.68x).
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

### 4.4 kdall42: the change against none, in one boot (`rehot_ab.sh` h1)

kdall42 = kdall41 + `kd_deleg_rehot`. One daemon (allow lists api torture
mm lkp paper grid net, fresh state, three learning passes and four more of
MWUM), then `kd_deleg_rehot` 10 and 0 in two rounds of alternating order,
10 s per point (`data/h1.txt`). Rates of both rounds, and the ratio of the
means (10 over 0):

| case | 16 | 32 | 48 | 60 |
|---|---|---|---|---|
| SQLite readers, queries/s | 386+378 k / 408+407 k (**1.07**) | 299+298 k / 346+344 k (**1.16**) | 287+286 k / 354+352 k (**1.23**) | 415+410 k / 425+421 k (1.02) |
| lock1, ops/s | 12.7+13.4 M / 14.7+14.4 M (**1.12**) | 17.3+16.4 M / 17.6+18.7 M (**1.08**) | 18.0+18.4 M / 18.2+18.0 M (0.99) | 19.0+19.5 M / 19.5+19.0 M (1.00) |
| shared UDP socket, round trips/s | 2.51+2.48 M / 2.53+2.43 M (1.00) | 2.87+2.83 M / 2.76+2.87 M (0.99) | 2.98+2.95 M / 2.94+2.80 M (0.97) | 2.95+2.99 M / 2.86+2.96 M (0.98) |
| futex wait, ops/s | 3.72+3.66 M / 3.79+3.79 M (1.03) | 3.62+3.51 M / 3.59+3.50 M (0.99) | 3.53+3.58 M / 3.58+3.59 M (1.01) | 3.51+3.51 M / 3.57+3.54 M (1.01) |
| futex mutex, ops/s | 9.69+9.90 M / 9.72+9.03 M (0.96) | 9.45+9.55 M / 10.1+9.17 M (1.01) | 10.1+9.52 M / 9.27+9.54 M (0.96) | 9.23+9.88 M / 9.56+9.31 M (0.99) |
| FxMark MWRM | 396+362 k / 396+360 k (1.00) | 385+355 k / 387+353 k (1.00) | 273+354 k / 362+347 k (1.13) | 292+348 k / 363+351 k (1.12) |
| FxMark MWUM | 573+583 k / 582+574 k (1.00) | 547+532 k / 559+559 k (1.04) | 512+511 k / 515+526 k (1.02) | 497+515 k / 506+499 k (0.99) |

* SQLite: with the change the lock re-enters delegation 2-3 times as often
  (`mode_enter` 83 k against 29 k per point at 32) and twice as many
  sections are delegated at 32 (5.9 M against 3.0 M) and 1.5 times at 48;
  0 handbacks in every SQLite point.
* lock1 (`files->file_lock`) gains at 16 and 32, where its queue drains and
  refills; at 48-60 it hardly ever leaves delegation (650-2 900 entries
  per point) and nothing changes.
* UDP and futex: 1-35 entries per point, the change cannot act; their
  differences (0.96-1.03) are the spread of single runs.
* MWRM and MWUM: their first round with rehot 0 still met learning misses
  (up to 60 k handbacks per point for MWRM and 140 k for MWUM at 48-60,
  `hb_miss`),
  which is where their lower values come from, not from the change (the
  rename mutex re-enters 140-740 times per point either way; MWUM's rwsem
  has no mode).
* Delegated runs: `hb_region` 0 in every SQLite, UDP and futex point, at
  most 5 in lock1, up to 207 in MWRM and 200-300 per point in MWUM (an upper bound of handbacks
  with a per-CPU region open, AGENTS.md); `done_in_region` 0 everywhere;
  per-CPU lock bytes 0 of 64 before, after learning and at the end; no
  kernel complaint.

### 4.5 kdall42, kd off against kd on in one boot (`fx_ab.sh` f1)

Two rounds, off (no daemon: delegation off) and on (the converged state of
h1) alternating, 10 s per point (`data/f1.txt`):

| case | 32: off / on (on/off) | 48 | 60 |
|---|---|---|---|
| SQLite readers, queries/s | 254+255 k / 335+344 k (**1.33**) | 152+152 k / 335+350 k (**2.25**) | 131+132 k / 403+426 k (**3.16**) |
| FxMark MWUM | 600+607 k / 601+544 k (0.95) | 589+588 k / 509+516 k (0.87) | 559+557 k / 496+490 k (0.88) |
| FxMark MWRM | 382+382 k / 349+350 k (0.91) | 363+365 k / 353+353 k (0.97) | 361+364 k / 353+352 k (0.97) |

* SQLite delegated 5.2-16.5 M sections per point, 0 handbacks. Against
  the native twin of kdall41 (kdnat22, other boot, indicator only:
  250 / 149 / 128 k) kd on is 1.36x / 2.30x / 3.25x; against kdall41's own
  kd on (q1, other boot) +16-18 % at 32 and 48, the same at 60.
* MWUM (unlink in one shared tmpfs directory) and MWRM delegate (0.65-2.1
  M sections per point, 0-550 handbacks, `hb_region` up to 508 per point
  in MWUM: an upper bound) and lose 3-13 %. Both sections are long (path
  lookup, dentry and inode work of the file being unlinked or renamed) and
  mostly touch the calling process's own entries; the combiner must fetch
  them from the waiter, and only the directory's few shared lines stay in
  its cache. Without delegation kd's plain rwsem and mutex paths already
  hold these cases above native. Leaving these two sites plain (out of the
  allow lists) would give their kd-off rates; not done here, since MWRM
  delegated was ahead across nodes in an earlier round (1.00-1.05 at
  48-64, `../extable-20261124-64cpu/`).
* kdall42 correctness (`data/k42-correctness.txt`): run_corr plain and
  delegated 246 points each, 0 failed; locktorture ww_mutex, mutex and
  rwsem 2 runs each SUCCESS; test-ww_mutex passed; mm_stress 16/32/64 ok;
  0 kernel complaints; per-CPU lock bytes 0 of 64 after every step.

## 5. Nano with the quick re-entry (kdnat23, `nano_rehot.sh` nr1)

kdnat23 = native twin of kdall42 (CONFIG_KDLOCK_ALL off, stats on,
`virt_spin_lock_key` 0). Per point: Native and TCLock once, kd with
`kd_deleg_rehot` 10 and 0 twice each in alternating order; 2 s per run
after 1 s warm-up; every data oracle passed (168 runs), no kernel
complaint (`data/nr1.jsonl`). Mops/s, kd as the mean of its two runs:

| profile | N | Native | TCLock | kd, rehot 0 | kd, rehot 10 | 10 / 0 | kd (10) / TCLock | share delegated, 0 -> 10 |
|---|---|---|---|---|---|---|---|---|
| spin, list of 4 | 4 | 2.85 | 2.93 | 2.64 | 2.74 | 1.04 | 0.93 | 0 -> 0 |
| | 6 | 2.79 | 3.07 | 2.77 | 2.62 | 0.95 | 0.85 | 0 -> 0 |
| | 8 | 2.75 | 3.54 | 3.45 | 4.77 | **1.38** | **1.35** | 0.46 -> 0.81 |
| | 12 | 2.79 | 3.59 | 5.59 | 6.42 | **1.15** | 1.78 | 0.86 -> 0.96 |
| | 16 | 2.78 | 3.50 | 6.12 | 6.42 | 1.05 | 1.84 | 0.90 -> 0.97 |
| | 32 | 2.76 | 3.47 | 6.08 | 6.86 | **1.13** | 1.98 | 0.87 -> 0.96 |
| | 60 | 1.89 | 3.49 | 9.29 | 9.28 | 1.00 | 2.66 | 1.00 -> 1.00 |
| spin, list of 8 | 4 | 1.59 | 2.22 | 1.49 | 1.50 | 1.01 | 0.68 | 0 -> 0 |
| | 6 | 1.58 | 2.94 | 1.49 | 1.58 | 1.06 | 0.54 | 0 -> 0 |
| | 8 | 1.52 | 3.33 | 3.14 | 4.74 | **1.51** | **1.42** | 0.69 -> 0.89 |
| | 12 | 1.61 | 3.44 | 5.95 | 6.97 | **1.17** | 2.02 | 0.91 -> 0.97 |
| | 16 | 1.56 | 3.45 | 5.14 | 6.55 | **1.27** | 1.90 | 0.88 -> 0.96 |
| | 32 | 1.55 | 3.42 | 6.05 | 7.04 | **1.16** | 2.06 | 0.93 -> 0.97 |
| | 60 | 1.02 | 3.41 | 9.63 | 9.64 | 1.00 | 2.83 | 1.00 -> 1.00 |
| mutex, list of 8 | 4 | 1.40 | 1.65 | 1.50 | 1.41 | 0.94 | 0.85 | 0 -> 0 |
| | 6 | 1.35 | 2.41 | 1.90 | 2.40 | **1.26** | 0.99 | 0.43 -> 0.70 |
| | 8 | 1.45 | 2.78 | 4.43 | 4.47 | 1.01 | 1.61 | 0.99 -> 1.00 |
| | 16 | 1.39 | 2.79 | 4.39 | 4.86 | 1.11 | 1.74 | 1.00 -> 1.00 |
| | 32 | 1.40 | 2.97 | 4.37 | 4.72 | 1.08 | 1.59 | 1.00 -> 1.00 |
| | 60 | 0.94 | 2.73 | 4.49 | 4.50 | 1.00 | 1.65 | 1.00 -> 1.00 |
| spin, rcuht | 4 | 3.32 | 2.46 | 3.91 | 3.84 | 0.98 | 1.56 | 0 -> 0 |
| | 8 | 3.11 | 4.07 | 5.12 | 5.79 | **1.13** | 1.42 | 0.84 -> 0.94 |
| | 16 | 2.93 | 4.12 | 7.86 | 7.88 | 1.00 | 1.91 | 1.00 -> 1.00 |
| | 60 | 1.69 | 2.80 | 5.90 | 5.91 | 1.00 | 2.11 | 1.00 -> 1.00 |

(mutex at 12 and rcuht at 6, 12, 32: 1.00-1.01, in `data/nr1.jsonl`.)

* At 8 workers kd is now ahead of TCLock on every profile (1.35-1.61x);
  with rehot 0 it was behind on the spin lists (0.94-0.97x), as in nl2.
* Where the queue sometimes drains (8-32 workers) the share of sections
  delegated rises from 46-93 % to 81-97 %, and the rate by 5-51 %. At 60
  workers the lock never leaves delegation and nothing changes.
* Below 8 workers kd does not delegate at all (the entry depth of 6
  waiters), runs Native's rate, and TCLock leads on the 8-node spin list
  (0.54-0.68x). Entering at a smaller depth would need to know the section
  length: with one cache line in the section, delegation at 3-4 waiters
  loses 2-3 % to the plain lock (LOCKS.md, `kd_deleg_enter`); with eight
  lines TCLock's lead at 4-6 workers suggests it would gain. Open.

## Files

| file | content |
|---|---|
| `nano_pmu.sh`, `data/p1.jsonl`, `data/prof-p1/` | nano with hardware counters (not usable, section 1.4) and profiles at 60 |
| `newapps.sh`, `data/n1-runs.txt`, `data/prof-n1/` | first screening, native (PostgreSQL -C; the MariaDB and FxMark parts failed, section 3) |
| `newapps2.sh`, `na2_on.sh`, `data/a2-runs.txt`, `data/prof-a2/` | second screening, kdall41 kd off / on |
| `sq_dive.sh`, `data/d1.txt` | SQLite with delegation: counters, mode rules, NUMA order |
| `sq_ab2.sh`, `data/q2*.txt` | SQLite kd off call graphs; entry rule A/B |
| `rehot_ab.sh`, `data/h1.txt` | kdall42: quick re-entry against none |
| `fx_ab.sh`, `data/f1.txt` | kdall42: kd off against kd on (MWUM, MWRM, SQLite) |
| `data/k42-correctness.txt` | kdall42 correctness checks |
| `nano_rehot.sh`, `data/nr1.jsonl`, `data/nr1.txt` | kdnat23: nano with and without the quick re-entry, Native, TCLock |
| `pmuall.sh`, `pmutest.sh`, `data/pmu2.txt` | kdnat23: cache-line transfers per section (section 6) |
| `clattr.sh` | sampling the miss events by function: not usable in the VM (section 6.1) |
| `post_sweep.sh`, `data/post_sweep.txt` | one worker, 0/64/256 rounds between operations (section 7) |
| `ldb_wait.sh`, `data/ldb-w1.txt`, `data/ldb-w2.txt` | LevelDB: thread states and system calls per lookup (section 8) |
| `tc_ab.sh`, `tc_table.py`, `data/t1-crashed.txt`, `data/t4.txt` | kdtc1: Native / kd / TCLock on file_lock and flc_lock (section 9) |
| `nano4.sh`, `data/n4.jsonl`, `data/n4.txt` | kdtc1: nano spinlock profiles with Native, kd, TCLock, ShflLock (9.3) |
| `enter_ab.sh`, `data/en1.txt`, `adapt_ab.sh`, `data/ad1.txt` | kdall42: entry depth and mode policy A/Bs (9.4) |

## 6. Cache lines per handover: kd, TCLock, Native (kdnat23, `pmuall.sh`, `pmutest.sh`, `data/pmu2.txt`)

The user asked (2026-11-26) for the analysis down to the cache lines moved.

### 6.1 Counting that is valid in this VM

`perf stat -a` over 3 s in the middle of a 12-s run (spin, list of 2 and 8
nodes, 64 rounds between operations, daemon for kd). The window is checked:
the cycles counted equal workers x 3 s x 2.8 GHz (`busy` 0.91-0.95 at 16
and 60 workers). The first attempt (`nano_pmu.sh`, section 1.4) started its
window before many runs had begun; that was the fault, not the PMU.
Sampling the IP of these events (`clattr.sh`) is not usable here: the
guest receives the overflow interrupt late, after a VM exit, and the
samples land in timer code; it also slows the run by 15 %.

Events: loads served by another core's cache in the same socket
(`mem_load_l3_hit_retired.xsnp_fwd` + `xsnp_no_fwd`), by the other socket
(`mem_load_l3_miss_retired.remote_hitm` + `remote_fwd`), and stores and
`prefetchw` that had to fetch a line for ownership (`l2_rqsts.rfo_miss`).
Per operation (= per critical section):

| workers | lock | list | Mops | ns/op | loads, same socket | loads, other socket | RFO misses | delegated |
|---|---|---|---|---|---|---|---|---|
| 1 | all three | 2 or 8 | 10.5 | 95 | 0.00 | 0.00 | 0.00 | - |
| 16 | Native | 2 | 4.90 | 204 | 5.84 | 0.00 | 3.41 | - |
| 16 | Native | 8 | 1.51 | 662 | 13.31 | 0.01 | 5.00 | - |
| 16 | kd | 2 | 7.90 | 127 | 6.81 | 0.00 | 10.99 | 93 M |
| 16 | kd | 8 | 8.75 | 114 | 6.58 | 0.00 | 10.72 | 105 M |
| 16 | TCLock | 2 | 4.45 | 225 | 5.20 | 0.00 | 17.90 | - |
| 16 | TCLock | 8 | 4.23 | 236 | 4.88 | 0.00 | 18.08 | - |
| 60 | Native | 2 | 3.02 | 331 | 3.92 | 2.25 | 3.48 | - |
| 60 | Native | 8 | 0.99 | 1010 | 8.50 | 5.59 | 5.48 | - |
| 60 | kd | 2 | 9.41 | 106 | 7.95 | 0.02 | 13.09 | 114 M |
| 60 | kd | 8 | 9.35 | 107 | 8.06 | 0.02 | 13.40 | 113 M |
| 60 | TCLock | 2 | 3.83 | 261 | 5.43 | 0.07 | 18.30 | - |
| 60 | TCLock | 8 | 3.53 | 283 | 5.61 | 0.07 | 18.05 | - |

The three locks move about as many lines per section: kd 17-21, TCLock
23, Native 9-20. kd and TCLock move the same number whether the list has 2
or 8 nodes (the data stays with the combiner); Native moves 7-8 more for 6
more nodes. TCLock (NUMA order) and kd (NUMA order) keep the handover on
one socket at 60 workers (0.02-0.07 loads from the other socket); Native
pulls 2.3-5.6 lines per section from the other socket.

### 6.2 Which lines, and which wait on the lock holder

From the code, per section, in steady state with a deep queue.

**TCLock** (spin port with NUMA order, prefetching and WWJUMP, as built).
Its queue node is two lines: A (`next`, `rsp`, `cpuid`, `irqs_disabled`,
`socket_id`) and B (`locked`/`completed`, which the waiter polls).

| who | step | lines | kind | on the holder's critical path |
|---|---|---|---|---|
| waiter | fast-path cmpxchg on the lock word, later `xchg_tail` | lock word x2 | RFO x2 | no |
| waiter | saves 6 registers on its stack and `rsp` in node line A; resets node line B | A, B | RFO x2 | no |
| waiter | links itself: `prev->next = me` | predecessor's line A | RFO | no |
| waiter | after completion: reads B, then `rsp` from A | B, A | load x2 | no |
| waiter | `prefetchw` of its 6 stack lines before it resumes | own stack x6 | RFO x6 | no |
| combiner | `komb_spin_unlock` reads the lock word | lock word | load | yes |
| combiner | `get_next_node()`: `next_node->next`, then `check_irq_node(next_node->next)` | line A of the next node, then of the node after it | load x2, **the second depends on the first** | **yes** |
| combiner | `prefetchw` of the next waiter's 6 stack lines | next waiter's stack x6 | RFO x6 (prefetch) | no (one section ahead) |
| combiner | context switch stores `rsp` into the served waiter's line A; marks its line B completed | A, B | RFO x2 | buffered |
| | **sum** | | **5 loads, 19 RFO** | **~2.5 misses in a row** |

Measured: 4.9-5.6 loads and 17.9-18.3 RFO per section.

**kd** (spin class, delegation mode). Its node is one line; the packet four.

| who | step | lines | kind | on the holder's critical path |
|---|---|---|---|---|
| waiter | fast-path cmpxchg, the slow path reads the lock word, `xchg` on the tail | lock word | RFO x2, load x1 | no |
| waiter | stores its continuation into the packet; resets its node; links `prev->next` | packet x~3, own node, predecessor's node | RFO x5 | no |
| waiter | after RESUME: reads its node, then loads registers from the packet (`kd_finish_resume`) | node, packet x~4 | load x5 | no |
| combiner | while section n runs: `prefetch` next node, `prefetchw` its packet (4 lines) | node, packet x4 | load x1, RFO x4 (prefetch) | no (one section ahead) |
| combiner | `state = RESUME` | node | RFO | buffered |
| combiner | lock word | - | - | not touched per section: the combiner holds the lock for the whole session |
| | **sum** | | **~7 loads, ~12 RFO** | **0** |

Measured: 6.6-8.1 loads and 10.7-13.4 RFO per section.

### 6.3 Time = misses that wait on each other

A transfer from another core costs about 75 ns on one socket and 110 ns
across, read off Native itself: each extra list node adds 76 ns at 16
workers ((662-204)/6) and 113 ns at 60 ((1010-331)/6). Native's holder
must take the lock word and walk the list, each node's address coming from
the one before:

| | misses in a row per section | x latency | predicted | measured |
|---|---|---|---|---|
| Native, list of 2, 16 workers | 3 (lock word + 2 nodes) | 75 ns | 225 ns | 204 ns |
| Native, list of 8, 16 workers | 9 | 75 ns | 675 ns | 662 ns |
| Native, list of 2, 60 workers | 3 | 110 ns | 330 ns | 331 ns |
| Native, list of 8, 60 workers | 9 | 110 ns | 990 ns | 1010 ns |
| TCLock, 16 workers | ~2-2.5 (next node, then the node after it; lock word) + its own work | 75 ns | 150-190 ns + work | 225-236 ns |
| kd, 16-60 workers | 0 + its own work (enter/exit of the copy, the body in L1, session bookkeeping) | - | - | 106-127 ns |

So TCLock is not slower because it moves more data: its combiner waits,
every section, for the line of the next waiter's node and then for the line
of the waiter after it (to check its interrupt flag), one after the other;
kd's combiner has asked for everything it needs a whole section earlier and
never waits for a line. Native is slowest because every one of its
transfers sits on that path.

## 7. Why some nano profiles run faster with many workers than with one

The user asked (2026-11-26) why nano throughput with many threads can
exceed the single-thread rate. One worker, Native (`post_sweep.sh`,
`data/post_sweep.txt`): the lock, the section (the list, in L1) and the
unlock take 12-23 ns; the work between two operations (`post`) takes about
70 ns at 64 rounds and 350 ns at 256 rounds:

| one worker | post 0 | post 64 | post 256 |
|---|---|---|---|
| spin, list of 8 | 22.9 ns (43.6 Mops) | 92.7 ns (10.8) | 369.5 ns (2.71) |
| mutex, list of 8 | 21.1 ns (47.5) | 93.2 ns (10.7) | 370.2 ns (2.70) |
| rwlock writer, list of 8 | 13.3 ns (75.0) | 92.8 ns (10.8) | 369.4 ns (2.71) |

A single worker does both serially, so its rate is 1 / (section + post).
With N workers the posts run on N CPUs at once and only the sections, with
their handovers, queue for the lock, so the rate is at most
min(N / (section + post + handover), 1 / (section + handover)).

* The grid gives spinlocks 64 rounds (93 ns per operation alone) and the
  other families 256 (370 ns). A kd combiner serves a section in about 105
  ns (rwlock writers) to 220 ns (mutex, rwsem, which also wake their
  waiters): far less than 370 ns, so with enough workers the rate passes the
  single worker's, up to 1/105 ns = 9.5-10 Mops for rwlock writers (3.5-3.8x
  the single worker, nl2) and 1/220 ns = 4.5 Mops for mutex and rwsem
  (1.75x). For spinlocks one worker needs 93 ns and the combiner 104-108,
  so no spin profile passes its single-worker rate.
* Native and TCLock pass it only where their handover is short: Native at
  2 workers on a list of 2 (5.3 Mops, 1.95x: two threads overlap each
  other's post, and a handover of 3 misses, 225 ns, is less than the 370 ns
  post), TCLock on rwsem with 20 % writes (readers run in parallel). With 8
  nodes Native's handover (9 misses) is longer than the post, and it never
  passes the single worker.
* rcuht has no work between operations (post 0): nothing runs in parallel
  outside the lock, so every backend is below its single worker (20-30
  Mops), except readers of the rw families, which share the lock.

## 8. LevelDB: why the papers gain and kdlock does not (kdnat23, `ldb_wait.sh` w1, w2)

The user asked (2026-11-26) whether our LevelDB workload is wrong, since
the reference papers report gains. Two papers report LevelDB gains, and
each changes something other than how a kernel lock hands over:

* **TCLocks (OSDI '23, Fig. 6)** evaluates *user-space* locks: LevelDB's
  `pthread_mutex` is replaced through LiTL interposition by TCLock's
  user-space lock, on a stock kernel ("Stock" is the glibc mutex). Its
  database (1 M keys) stays mapped; the limit is LevelDB's own global
  mutex (two acquisitions per `Get`) and the cache shard mutexes.
* **IntervalVM (SOSP '25, Fig. 15b)** makes the address-space lock
  range-based, so `mmap`/`munmap` of different table files run in
  parallel. Its workload is 2 M entries of 4 KiB (3 200 tables against a
  table cache of 990), so lookups keep opening and evicting tables.

Both configurations were reproduced here (`../plain-20261119-64cpu/`
section 8 and `psearchy-leveldb-published-curves.md`, which has the
sources): "open50k" keeps every table open (the TCLocks regime), "ivm" is
IntervalVM's. What the threads do, by 40 samples of every thread's state
and kernel stack per point, and the system calls per lookup (native kernel
kdnat23, `data/ldb-w1.txt`, `data/ldb-w2.txt`):

| config | threads | lookups/s | mmap + munmap per lookup | asleep in futex (LevelDB's mutexes) | asleep for `mmap_lock` (in `vm_mmap_pgoff` + `__vm_munmap`) | running | other |
|---|---|---|---|---|---|---|---|
| ivm | 4 | 58 k | 1.01 + 1.01 | 20 % | (not split in w1) | 71 % | 9 % |
| ivm | 16 | 47-54 k | 0.93 + 0.93 | 34 % | 24 % (16 + 8) | 25 % | 17 % |
| ivm | 60 | 42-44 k | 0.65 + 0.65 | 59 % | 24 % (14 + 10) | 6 % | 11 % |
| open50k | 4 | 773 k | 0 | 33 % | 0 | 66 % | 1 % |
| open50k | 16 | 1.30 M | 0 | 7 % | 0 | 90 % | 4 % |
| open50k | 60 | 645 k | 0 | 2 % | 0 | 91 % | 7 % |

* **ivm: the IntervalVM regime is reproduced** (24 % of thread time asleep
  for the mmap lock at 16 threads; the paper reports up to 40 % at 12-16 on
  Linux 6.8, by lock_stat, which also counts time spinning). The futex waits are largely the same problem one level up:
  LevelDB 1.20's `LRUCache::Insert` evicts the oldest table while holding
  the cache shard's mutex, and the table's deleter calls `munmap`
  (`util/cache.cc` `Insert` -> `FinishErase` -> `Unref` -> `DeleteEntry` ->
  `~PosixMmapReadableFile`). A thread that waits for the mmap lock in
  munmap holds a LevelDB mutex, and the other threads queue on that mutex.
  IntervalVM removes the cause (mmap and munmap of different files no
  longer exclude each other). A different implementation of the same
  exclusive lock cannot: the sections stay serial, and they are long, since
  munmap zaps the 2 MB table's page tables and flushes the TLB on every CPU
  running the process (IPIs to up to 60 CPUs). The TLB flush is a frontier
  for kd (only the origin may do it), so munmap sections are handed back
  there; the mmap writers wait for munmap's read-held zap phase and sleep,
  so the queue holds 2 sections per session. Hence kd on/off 1.00-1.03.
* **open50k: no kernel lock at all.** 90 % of the threads run in user space
  at 16 and 60 threads, yet throughput halves from 16 to 60: the cost is
  LevelDB's own lines (the global mutex, the memtable and version
  reference counts it guards, the cache shard mutexes) bouncing between
  cores and sockets. This is what TCLocks' user-space lock combines; a
  kernel lock cannot reach it.

So our LevelDB workloads are the papers' workloads; the gains in those
papers come from replacing LevelDB's user-space mutex (TCLocks) or from
splitting the address-space lock by range (IntervalVM), neither of which a
kernel lock replacement does.

## 9. More baselines: TCLock on kernel lock objects, ShflLock in nano (2026-11-26)

The user asked (2026-11-26) for more baselines: TCLock wherever the
critical sections measured before can run under it without changing code,
taken from the micro benchmarks where kd gained; whether to add CNA or
ShflLock to nano was left to us. Benchmark classes used from here on:

| class | what | locks |
|---|---|---|
| **nano** | `kd_bench`, our own module: lists of 2-8 nodes, TCLock's rcuht table | the module's own lock objects |
| **micro** | will-it-scale and lkp tests | kernel lock objects reached by system calls |
| **macro** | the applications analysed in sections 2-8: SQLite, Apache, LevelDB, FxMark | kernel lock objects reached by the applications |

### 9.1 How TCLock reaches kernel lock objects (kdtc1)

kdtc1 is a native-lock kernel in which a few lock fields are switchable
per object (`CONFIG_KDLOCK_API`, KERNEL_INTEGRATION 4b): with the new core
parameter `kd_api_tc`, a `spinlock_t` object initialised while it is set
uses the original TCLock spinlock (tclock_backend's `komb_spin_lock` /
`komb_spin_unlock`, unchanged, NUMA order on), registered by
`bench/tcglue`; `kd_api` gives kd, neither gives native. Each benchmark
process takes its backend when its objects are created, so Native, kd and
TCLock alternate at every point of one boot (`tc_ab.sh`). The objects:
`files_struct.file_lock` (will-it-scale lock1, lock2, dup1, open1, open2,
threads of one process) and `file_lock_context.flc_lock` (lock2: one file;
SQLite: the database file). No critical section changes.

**Where TCLock cannot be used without changing code**, found in this order:

1. **A section that sleeps.** `alloc_fd()` grows the file table inside the
   `file_lock` section (`expand_files()` drops the lock, allocates, takes it
   again). Run by TCLock's combiner on the waiter's stack, the allocation
   path checks a stack canary that is not the combiner's: kernel panic,
   "stack-protector: Kernel stack is corrupted in: expand_files" (dup1 at
   32 threads, run t1; lock1 at 48, run t2). Avoided for the comparison by
   starting every will-it-scale process, for all three backends, with a
   file table that is already large enough (one descriptor at 300 in the
   launching shell), so no table grows under contention.
2. **A waiter that must give up its CPU.** TCLock's spin wait (the rcuht
   version this port keeps) calls `schedule()` when another task is
   runnable on its CPU; that switch happens on TCLock's per-CPU shadow
   stack: kernel panic, "stack-protector ... in __schedule" (open2 at 60
   threads, run t3). TCLock is therefore measured up to 32 threads (`TC_MAX_N`),
   where every case completed.
3. **The rwsem and mutex ports need every task registered.** TCLock's
   rwsem and mutex keep per-task state that the port replaced by explicit
   registration of fixed-affinity benchmark workers; arbitrary kernel
   tasks (page faults, mmap, rename) cannot use them. So no TCLock for the
   mmap lock (will-it-scale mmap1, mmap2, brk1, page faults; LevelDB;
   Apache), directory rwsems and the rename mutex (FxMark MRDM, MWRM,
   MWUM), the futex hash bucket (its section reads `current`) or the UDP
   reader queue (taken with softirqs off, which the port does not support).

### 9.2 Micro and macro: Native / kd / TCLock in one boot (kdtc1, run t4, `data/t4.txt`)

10 s per point, one run per point, order rotated per point; kd with one
daemon (allow lists api grid) after two learning passes. Rates in
operations (SQLite: queries) per second:

| case | N | Native | kd | TCLock | kd/Native | TCLock/Native | kd: delegated per point |
|---|---|---|---|---|---|---|---|
| lock1 | 8 | 9.92 M | 9.88 M | 14.4 M | 1.00 | **1.45** | 0 |
| lock1 | 16 | 8.81 M | 9.96 M | 10.3 M | 1.13 | 1.16 | 78 M |
| lock1 | 32 | 10.2 M | 9.34 M | 10.4 M | 0.92 | 1.02 | 73 M |
| lock1 | 48 | 6.51 M | 9.54 M | (crashes) | **1.46** | - | 76 M |
| lock1 | 60 | 5.75 M | 9.17 M | (crashes) | **1.59** | - | 73 M |
| lock2 | 8-60 | 2.28-3.69 M | 2.29-3.68 M | 3.52-4.00 M (8-32) | 0.97-1.03 | 0.99-1.11 | 0-761 |
| dup1 | 8 | 1.79 M | 2.01 M | 2.04 M | 1.12 | 1.14 | 54 M |
| dup1 | 16 | 1.86 M | 2.01 M | 2.31 M | 1.08 | 1.24 | 63 M |
| dup1 | 32 | 1.84 M | 2.16 M | 2.23 M | 1.17 | 1.22 | 68 M |
| dup1 | 48 | 1.00 M | 2.13 M | (crashes) | **2.13** | - | 68 M |
| dup1 | 60 | 1.04 M | 2.18 M | (crashes) | **2.10** | - | 70 M |
| open1 | 16 / 32 | 1.84 / 1.83 M | 2.18 / 2.19 M | 2.15 / 2.12 M | 1.18 / 1.19 | 1.17 / 1.16 | 68-69 M |
| open1 | 48 / 60 | 1.08 / 1.05 M | 2.29 / 2.20 M | (crashes) | **2.11 / 2.10** | - | 71-73 M |
| open2 | 16 / 32 | 1.80 / 1.78 M | 2.20 / 2.28 M | 2.19 / 2.19 M | 1.22 / 1.28 | 1.21 / 1.23 | 69-73 M |
| open2 | 48 / 60 | 1.12 / 1.05 M | 2.30 / 2.20 M | (crashes) | **2.05 / 2.09** | - | 71-74 M |
| SQLite | 8 | 446 k | 460 k | 473 k | 1.03 | 1.06 | 0 |
| SQLite | 16 | 343 k | 341 k | 581 k | 0.99 | **1.69** | 0 |
| SQLite | 32 | 251 k | 249 k | 624 k | 0.99 | **2.49** | 558 (561 handed back) |
| SQLite | 48 / 60 | 141 / 122 k | 145 / 121 k | (crashes) | 1.03 / 1.00 | - | 0 |

kd: 0 handbacks, `hb_region` 0 and `done_in_region` 0 in every
file_lock point; no kernel complaint in t4.

* **The file table lock (lock1, dup1, open1, open2).** At 16-32 threads,
  on one socket, kd and TCLock are level (1.08-1.28 over native, TCLock
  1.16-1.24); at 8 threads TCLock is ahead on lock1 (1.45; kd does not
  delegate there, the entry rule waits for 6 waiters). At 48-60 threads,
  across the sockets, kd is 1.46-2.13x native, where TCLock cannot run.
* **SQLite: TCLock is ahead at 16-32** (1.69x and 2.49x native). kd on
  kdtc1 does not delegate it: on this kernel the section's insertion into
  the per-CPU global lock list (`locks_insert_global_locks()`, inside
  `locks_insert_lock_ctx()`) takes a *native* per-CPU spinlock, which the
  translator's per-CPU region analysis cannot bound ("region too long"),
  so every delegated section is handed back there and the site is switched
  off. On kdall42, where that lock is a kd lock, the same sections delegate
  with 0 handbacks: 408 k / 345 k / 353 k / 423 k queries/s at 16 / 32 /
  48 / 60 (h1, another kernel and boot), i.e. about 1.2x / 1.4x / 2.5x /
  3.5x the native rates above. TCLock's 581 k / 624 k at 16 / 32 is
  higher than kd's there; section 9.4 looks at why.
* lock2 (threads of one process locking one file) is limited by neither
  lock: about 1.0 for all three.

### 9.3 Nano with four backends: Native, kd, TCLock, ShflLock (kdtc1, `nano4.sh` n4, `data/n4.jsonl`)

ShflLock was added, CNA was not: ShflLock's spinlock (AQS) is in the
TCLock tree this repository already carries (`tclock_backend/aqs.c`, the
reader gate of TCLock's rwsem), so it runs as a fourth backend of the
spinlock profiles without new third-party code (`bench/kd_bench.c`
`KDB_SHFL`); CNA is an unmerged series of Linux patches against the native
queued spinlock and would have to be ported. Both are NUMA-aware queue
locks without delegation; one of them shows the class. One round, every
data oracle passed. Mops/s, and the least over the most operations of one
worker (fairness):

| profile | N | Native | kd | TCLock | ShflLock | kd/TCLock | kd/ShflLock | fairness: kd / TCLock / ShflLock |
|---|---|---|---|---|---|---|---|---|
| spin, list of 8 | 4 | 1.47 | 1.61 | 2.17 | 4.79 | 0.74 | 0.34 | 1.00 / 0.96 / **0.31** |
| | 8 | 1.59 | 4.88 | 3.45 | 1.56 | 1.42 | 3.13 | 0.96 / 0.99 / 1.00 |
| | 16 | 1.63 | 9.56 | 3.33 | 1.52 | 2.87 | 6.29 | 0.99 / 0.99 / 1.00 |
| | 32 | 1.54 | 8.25 | 3.41 | 1.50 | 2.42 | 5.50 | 0.98 / 0.99 / 1.00 |
| | 48 | 1.03 | 10.18 | 3.39 | 5.78 | 3.00 | 1.76 | 0.49 / 0.50 / **0.01** |
| | 60 | 1.04 | 10.00 | 3.36 | 7.80 | 2.98 | 1.28 | 0.86 / 0.85 / **0.00** |
| spin, list of 2 | 8 | 5.00 | 6.30 | 3.66 | 4.38 | 1.72 | 1.44 | 0.95 / 0.98 / 1.00 |
| | 32 | 5.09 | 6.64 | 3.71 | 4.11 | 1.79 | 1.62 | 0.99 / 0.99 / 1.00 |
| | 60 | 3.20 | 9.97 | 3.59 | 6.58 | 2.78 | 1.51 | 0.86 / 0.84 / **0.23** |
| spin, rcuht | 8 | 3.10 | 6.03 | 4.19 | 3.21 | 1.44 | 1.88 | |
| | 32 | 2.76 | 7.14 | 3.83 | 2.57 | 1.87 | 2.78 | |
| | 60 | 1.68 | 5.91 | 2.82 | 3.43 | 2.10 | 1.72 | |

(lists of 4 and the other counts in `data/n4.jsonl`.)

* On one socket (up to 32 workers) ShflLock moves the data like the
  native lock and runs at its rate (0.81-1.09 of native); kd is 1.4-6.3x
  ShflLock there.
* Across the sockets ShflLock reaches 2-7.5x native, but by starving
  workers: at 48-60 workers the least served worker gets 0-27 % of the
  most served one's operations (0.00 on the 8-node list at 60: some
  workers made no progress at all in 2 s). Its queue keeps the lock on one
  socket (and lets the releasing CPU take it again), which keeps the data
  in that socket's caches. kd stays 1.3-1.9x ahead of it while serving
  every worker (0.86 at 60; 0.49 at 48, where 16 workers of the second
  socket wait behind NUMA-ordered sessions of the first, as TCLock's 0.50
  does).
* At 4 workers ShflLock is fast on the 8-node list (4.79) for the same
  reason (fairness 0.31); kd does not delegate below 8 workers and runs the
  native algorithm, where TCLock also leads (section 5).
* TCLock against kd as before (sections 1, 5): kd 1.3-3.0x from 8 workers.

### 9.4 Why TCLock was ahead on SQLite at 16-32: kd's mode policy (kdall42, `enter_ab.sh` en1, `adapt_ab.sh` ad1)

At 16-32 processes kd delegated only 0.9-1.6 of the 4 file-lock
acquisitions per query; the lock left delegation mode 50-88 k times per
11-s point, and in plain mode every handover moves the file's lock list
(one line per reader process) to the next CPU. TCLock combines whenever a
waiter has a successor. Two in-boot A/Bs on kdall42, two rounds each
(ratios of the means to kdall42's defaults):

| setting | SQLite 8 | 16 | 32 | 48 | 60 | lock1 8 | 16 | 32 |
|---|---|---|---|---|---|---|---|---|
| default (adaptive: enter at depth 6, 3 samples; quick re-entry) | 481 k | 402 k | 343 k | 366 k | 426 k | 10.2 M | 14.4 M | 18.5 M |
| entry depth 3 or 2, 1 or 3 samples (en1) | 0.95-0.98 | 0.99-1.00 | 0.97-1.01 | 0.94-1.03 | 0.99-1.04 | 0.96-0.97 | 1.00-1.01 | 1.01-1.03 |
| leave delegation only on an empty queue (`kd_deleg_exit` 1) | 0.98 | 0.99 | 0.98 | 1.07 | 1.03 | 0.97 | 1.11 | 1.02 |
| **always delegation mode (`kd_adapt` 0)** | 0.97 | **1.41** | **1.80** | **1.28** | 1.05 | **1.59** | **1.13** | 1.06 |

With `kd_adapt` 0, SQLite: 565 k / 616 k queries/s at 16 / 32 (TCLock on
kdtc1: 581 k / 624 k, another kernel and boot), 469 k / 448 k at 48 / 60
where TCLock cannot run; sections delegated per point 19-24 M against
3.7-6.1 M; 0-3 handbacks, `hb_region` 0, `done_in_region` 0, per-CPU lock
bytes 0. lock1: 16.2 / 16.3 / 19.7 M at 8 / 16 / 32 (TCLock 14.4 / 10.3 /
10.4 M on kdtc1).

So the gap was not the delegation mechanism but when kd delegates: the
entry depth does not matter, because a spinlock loses its mode whenever
its queue drains and gets it back only through the queue heads' samples,
one per 128 contended acquisitions of a CPU. `kd_adapt` 0 is not a
general answer: it keeps every lock with an image in delegation mode, and
the adaptive mode exists because a short section at low contention loses
by delegating (spin with one line at 4 workers: 0.67 of native, LOCKS.md).
The direction this points to is a lock that stays in delegation mode while
it is hot (sampled every acquisition instead of every 128th once it has
delegated), so that SQLite-like locks behave as with `kd_adapt` 0 and
locks that never got hot stay plain. Not implemented yet.

### 9.5 kdall43: hot locks stay hot (`sticky_ab.sh` sb1)

The user's direction (2026-11-26): make it harder for a hot lock to turn
cold. kdall43 = kdall42 + `kd_deleg_cool` (64 shallow samples in a row
before a hot lock is cold again; 3 before) + `kd_deleg_sticky` (while a
spinlock or mutex is hot, every contended queue head enters delegation
mode when one waiter is behind it, without the 1-in-128 sampling, and a
session keeps the mode when the queue gets short). A lock still needs 3
deep samples (6 waiters) in a row to become hot. In-boot A/B, "new"
against kdall42's rule ("old": sticky 0, cool 3), two rounds in
alternating order (`data/sb1.txt`), ratio of the means:

| case | 4 | 8 | 16 | 32 | 48 | 60 |
|---|---|---|---|---|---|---|
| SQLite readers | | 1.05 | **1.39** (555 k) | **1.73** (594 k) | **1.33** (466 k) | 1.04 (450 k) |
| lock1 | | 1.13 | 1.14 | 1.07 | | 1.02 |
| dup1 / mmap1 | | | 1.03 / 0.99 | | | 0.99 / 1.01 |
| UDP shared / futex wait | | | 1.02 / 1.01 | | | 1.00 / 0.96 |
| FxMark MWRM | | | | 1.08 | | 1.04 |
| nano spin, 1 line, post 64 | 1.05 | 1.04 | 1.28 | | | |
| nano mutex, 1 line, post 256 | 1.00 | 1.02 | 1.00 | | | |

SQLite now delegates 17-22 M sections per point at 16-32 (old: 3.4-6.4 M)
and reaches TCLock's rates on kdtc1 (581 k / 624 k at 16 / 32, another
kernel: 0.95-0.96 of them); at 48-60, where TCLock cannot run, it stays
ahead of the old rule. Short sections at 4-16 workers do not lose (nano
spin 1.04-1.28, mutex 1.00-1.02). Handbacks 0-1 except mmap1 and MWRM (as
before), `done_in_region` 0, per-CPU lock bytes 0 of 64 after the run, no
kernel complaint. The futex wait point at 60 (0.96) is within the spread
of single runs (its two rounds: 3.36 / 3.50 M against 3.56 / 3.60 M).

## 10. Macro candidates from the user's list (2026-11-26, `macro2.sh`, `macro2_on.sh`, `exim_ab.sh`)

The user's list: the filebench personalities webserver, varmail and
webproxy; Exim, AFL and Metis wc (ShflLock paper); Metis histogram (CST,
ATC '17); PARSEC dedup and vips (IntervalVM); PHP-FPM with OPcache and
`pm=static`; Exim enqueueing 1 KiB messages from SMTP clients on
persistent connections; mergerfs metadata scans (several `du` over
disjoint hot directories, `cache.attr=0` and the defaults); an nginx
reverse-proxy cache fill (distinct cacheable GETs, flat cache directory
and `levels=1:2`, `use_temp_path=off`); git checkout with
`checkout.workers=N` of a directory of many small files (Go's
`test/fixedbugs`, 2049 files in one directory) and of a whole source tree
(Linux 7.0, about 90 k files).

Packages added with apt in the guest at the user's permission, services
disabled as before: `php-fpm` 8.5, `exim4-daemon-light` 4.99.1, `mergerfs`
2.40.2, `afl++` 4.33c, `golang-1.26-src` (for `test/fixedbugs`),
`libvips-tools` 8.18. PARSEC 3.0 (core and simulation inputs, from the
`cirosantilli/parsec-benchmark` release 3.0; downloaded on the cloud host
after the user allowed it, since the guest and host A could not reach
GitHub's release storage, then copied to the guest; sha256 `cbdc6a41...`
core, `378b3653...` inputs) was built in the guest with `g++-11` from
Ubuntu and `gettext`, with three portability changes to the bundled code:
OpenSSL 0.9.8 uses termios on Linux (glibc has no `termio.h`), its
`install` target skips the man pages (current `pod2man` rejects them),
and dedup is compiled with `-fcommon` (GCC 10 and later default to
`-fno-common`). Inputs `simlarge`: dedup `-c -p -v -t N` on `media.dat`
(184 MiB; the output decompresses to the input), vips `im_benchmark` on
`bigben_2662x5500.v` with `IM_CONCURRENCY=N`. One run takes 0.1-1.4 s, so a
point repeats it for 10 s and reports runs per second. Before that, vips
was run as Ubuntu's libvips 8.18 (`vips sharpen` + `vips resize` of a
12000x12000 RGB image, N threads); both are in the table.

Runs: kd off (perf call graphs at 60), two learning passes and kd on on
kdall43 (m1); native on kdnat23 (mn1; Exim again as mn2 after its spool
size was fixed: run m1 filled Exim's 4 GiB spool within every point, so
all its m1 values were the same 34.9 k/s and are void); Exim kd off/on in
two rounds after 15 learning passes (ex1); PARSEC as p1 (kdall43: off,
two learning passes, on) and pn1 (kdnat23), `data/p1-runs.txt`. One run per point otherwise,
10 s (Exim 4 s). Rates (Metis, vips: runs per second; mergerfs: du runs
per second; git: files per second):

| application | N | native | kd off | kd on | on/native | what limits it natively at 60 (`data/prof-mn/`) |
|---|---|---|---|---|---|---|
| filebench webserver | 32 / 48 / 60 | 661 / 670 / 613 k | 669 / 666 / 611 k | 890 / 938 / 955 k | **1.35 / 1.40 / 1.56** | futex hash bucket (87 % spinning); delegated 21-24 M sections, 0 handbacks |
| filebench varmail | 32 / 48 / 60 | 657 / 635 / 597 k | 647 / 643 / 590 k | 772 / 848 / 752 k | **1.17 / 1.34 / 1.26** | the same |
| filebench webproxy | 32 / 48 / 60 | 577 / 567 / 509 k | 580 / 571 / 518 k | 701 / 814 / 802 k | **1.22 / 1.44 / 1.57** | the same |
| **Exim enqueue** | 8 / 16 / 32 / 48 / 60 | 42 / 77 / 98 / 74 / 67 k | 42 / 77 / 102 / 90 / 98 k | 42 / 78 / 92 / 83 / 87 k | 1.00 / 1.01 / 0.94 / **1.12 / 1.30** | the spool directory's rwsem: 55 % OSQ + 9 % vCPU checks, from `open(O_CREAT)` (37 %) and `rename` (19 %) |
| Metis wc | 8-60 | 1.5-2.9 | | | 0.95-0.98 | user-space map/reduce; no kernel lock |
| Metis hist (2 GB) | 8-60 | 5.4-10.9 | | | 0.73-1.03 | the same; at 48 kd off and on 0.73-0.76 of native (one run) |
| AFL | 8 / 32 / 60 | 56 / 158 / 115 k | | | 1.00 / 1.01 / 0.97 | fork and exit of the target: page cache and unmap work (48 %), spinlocks 6 % |
| PHP-FPM + OPcache | 8 / 60 | 55 / 238 k | | | 1.00 / 1.00 | scales; no lock |
| mergerfs, `cache.attr=0` / defaults | 8 → 60 | 27 → 23 / 118 → 48 | | | 0.86-1.07 | FUSE request queue (`fiq->lock`): 82 % spinning natively, but kd off is as fast while idle, so the FUSE daemon's round trips set the rate |
| nginx proxy cache, flat / `levels=1:2` | 8 / 60 | 222 / 204 k (both) | | | 0.99-1.02 | nginx's own shared-memory mutex and the network stack; flat and `levels=1:2` equal |
| git checkout, flat directory | 8 → 60 | 73 → 41 k | | | 0.91-0.98 | git's workers: scheduler and interrupts; no dominant lock |
| git checkout, source tree | 8 → 60 | 35 → 49 k | | | 0.90-1.00 | scales |
| PARSEC dedup | 8 / 16 / 32 / 48 / 60 | 0.77 / 1.11 / 1.32 / 1.18 / 1.02 | 0.78 / 1.13 / 1.33 / 1.19 / 1.11 | 0.79 / 1.13 / 1.31 / 1.19 / 1.14 | 1.03 / 1.02 / 0.99 / 1.01 / 1.11 | the mmap lock taken for writing by `mprotect` (38 % OSQ + 6 % vCPU checks; glibc growing its arenas from `deflateInit` and `FragmentRefine`) and its TLB shootdowns (14 %); kd on delegated 33 k sections at 60, 0 handbacks, on/off 0.99-1.02 |
| PARSEC vips | 8 / 16 / 32 / 48 / 60 | 2.88 / 5.22 / 8.18 / 7.67 / 9.04 | 2.87 / 5.20 / 8.12 / 7.61 / 9.13 | 2.86 / 5.20 / 8.10 / 7.51 / 9.33 | 1.00 / 1.00 / 0.99 / 0.98 / 1.03 | user-space image operators (interpolation, convolution, colour space); kd on delegated 138 k sections at 60, 0 handbacks, on/off 0.99-1.02 |
| vips (libvips 8.18) | 8 / 32 / 60 | 0.51 / 0.84 / 0.41 | | | 0.96-1.06 | falls after 32 threads: scheduler and timer work, TLB shootdowns; no delegable lock |

* **Candidates for the macro set:** the three filebench personalities
  (delegation of the futex hash bucket: 1.17-1.57x native at 32-60
  threads, 0 handbacks) and **Exim** (1.12-1.30x native at 48-60, but from
  kd's plain rwsem path: kd off is 1.22-1.46x native there, delegation
  costs 9-11 %). Together with SQLite (3.2-3.5x) and Apache (1.24x) that
  gives six applications with a gain.
* **Exim's delegation**: its open and rename sections in the spool
  directory first missed for two learning passes (images of 71-77 k
  instructions, misses in uid/gid mapping, security hooks, timestamps,
  the directory's maple tree) and were switched off; after 15 passes they
  delegate (100-117 k sections per point, 24-29 handbacks) but lose 9-11
  %, as MWRM and MWUM: long directory sections that work mostly on the
  caller's own new file. Open: either leave such sites plain (a cost
  measure per site) or make their sessions pay.
* **PARSEC dedup** is the IntervalVM case: its threads serialize on the
  mmap lock in `mprotect`. The sections are long (VMA split and merge,
  page table changes, a TLB shootdown to every CPU of the process), so
  moving them to a combiner cannot gain; what helps is running them in
  parallel (IntervalVM's range lock). kd's plain rwsem path alone gives
  1.09x native at 60 (sleeping instead of OSQ spinning), delegation adds
  nothing. Not a candidate for delegation. **PARSEC vips** is user-space
  bound and scales to 60 threads; not a candidate either.
* Not candidates: Metis wc and hist, AFL, PHP-FPM, mergerfs, the nginx
  cache and git checkout are not limited by a kernel lock delegation can
  take (user-space work, fork/exit page work, FUSE round trips, nginx's
  own locks, the scheduler); vips falls with threads for scheduler and TLB
  work. kd on is 0.85-1.19 of kd off on them (single runs; the
  extremes are mergerfs and git, which delegate next to nothing).

## 11. File-system candidates with kernel lock contention, and dedup at more workers (2026-11-26)

The user's request: look for workloads that contend on kernel locks; try
Samba byte-range locking over SMB, dbench again, rsync incremental
snapshots with `--link-dest` into one fresh flat directory, and PARSEC
dedup at 80, 96 and 128 workers. Guest packages added with apt (services
disabled and inactive: `smbd`, `nmbd`, `winbind`): `samba` and
`samba-testsuite` 4.23.6, `cifs-utils` 7.4. Drivers: `macro2.sh`
(`smb-brl`, `smb-lockbench`, `dbench-tmpfs`, `dbench-ext4`, `rsync-link`;
descriptions at its top), `brl.c`, `macro2_on.sh` with `M2_ALLOW=fs`
(`bench/allow/fs.txt`: `filename_linkat` and three jbd2 lock users) and
`M2_LEARN=4`, `rsync_ab.sh`. Runs: f1 (kdall43, fresh boot: kd off with
profiles at 60, 4 learning passes, kd on), d2 (kdall43, fresh boot,
dedup), fn1/dn1 (kdnat23); `data/f1-runs.txt`, profiles in
`data/prof-fs/`. One run per point, 10 s.

| workload | N | native | kd off | kd on | off/native | on/native | on/off | delegated / handback / hb_region / done_in_region (on) |
|---|---|---|---|---|---|---|---|---|
| **rsync link-dest** (files/s) | 8 / 16 / 32 / 48 / 60 | 154 / 176 / 170 / 170 / 161 k | 234 / 292 / 327 / 337 / 317 k | 232 / 273 / 292 / 273 / 257 k | 1.52 / 1.66 / **1.92 / 1.98 / 1.97** | 1.51 / 1.55 / 1.72 / 1.60 / 1.60 | 1.00 / 0.93 / 0.89 / 0.81 / 0.81 | 1.2-2.5 M / 42-166 / 42-166 / 0 |
| dbench on ext4 (MB/s) | 8-60 | 5591 / 8671 / 11713 / 12139 / 11645 | 0.93-0.99 of native | | 0.93-0.99 | 0.90-1.04 | 0.94-1.05 | 8-37 k / 0-585 / 0 / 0 |
| dbench on tmpfs (MB/s) | 8-60 | 10.1 / 18.0 / 25.3 / 26.8 / 26.4 k | | | 0.99-1.03 | 0.97-1.01 | 0.97-1.01 | 0-212 / 0 |
| Samba, own ranges of one file (lock/unlock pairs/s) | 8 / 60 | 9190 / 6644 | | | 1.00-1.02 | 1.00-1.10 | 0.99-1.08 | 0 |
| Samba, smbtorture raw.bench-lock (locks/s) | 8 / 60 | 6527 / 1141 | | | 0.94-1.03 | 1.01-1.03 | 1.00-1.07 | 0 |
| PARSEC dedup (runs/s) | 60 / 80 / 96 / 128 | 1.03 / 1.06 / 1.04 / 1.06 | 1.08 / 1.13 / 1.14 / 1.17 | 1.12 / 1.14 / 1.12 / 1.18 | 1.05 / 1.06 / 1.09 / 1.11 | 1.09 / 1.07 / 1.08 / 1.12 | 0.99-1.03 | 26-79 k / 0-51 / 0 / 0 |

Per-CPU lock bytes 0 of 64 after every kd-on pass; no kernel complaint.

* **rsync link-dest is lock-bound and a candidate.** Each job stats the
  destination name (a negative lookup: `lookup_slow` takes the directory's
  `i_rwsem` for reading) and then links it (`filename_linkat` takes it for
  writing). Natively at 60 jobs 49 % of the time spins on the dentry
  spinlocks of that path walk (`dput`, `__dentry_kill`,
  `lockref_get_not_dead`) and 26 % in the rwsem's OSQ; with kd's plain
  paths (kd off) that contention is gone and 85 % of the time is the
  rwsem wait itself (writers 46 %, readers waiting for their era 39 %),
  at 1.5-2.0x native. Delegating the link sections loses 7-19 % of that
  (on/native still 1.5-1.7). An in-boot A/B (`rsync_ab.sh`,
  `data/ra1-runs.txt`; two rounds, 32 and 60 jobs, a fresh daemon with 4
  learning passes) rules out the two rwsem policies that act under
  delegation: delegation with the defaults 0.95 / 0.78 of kd off (the
  first point at 32 delegated nothing and ran at kd off's rate), with
  writer parking off 0.90 / 0.78, with `kd_rw_era_session` 0 0.90 / 0.78.
  The link sections (an image of 38 k instructions) work mostly on the
  caller's own source inode and new dentry, like Exim's open/rename
  sections and FxMark MWRM/MWUM. Open: where the delegated session spends
  the time (a `ksample` profile of the combiner), or keeping such
  rwsem writer sites plain.
* **dbench**: on tmpfs nothing contends (34 % of the time is AppArmor's
  `task_kill` hook: dbench checks with `kill(pid, 0)` whether its parent
  lives). On ext4 about 25 % is jbd2 waiting: `j_checkpoint_mutex` in
  `add_transaction_credits` (6.6 %, long sections with I/O),
  `j_state_lock` readers in `start_this_handle` (3.9 %), the commit wait
  queue in `jbd2_log_wait_commit` (3.3 %). With those users allowed,
  8-37 k sections delegate and the rate stays at 0.90-1.04 of native, as
  in the lkp round (0.90-0.93, nothing delegated then). Not a candidate.
* **Samba byte-range locks** do not contend on a kernel lock: every
  client gets its own smbd, but at 8 clients 69 % of the smbd time is
  `share_mode_do_locked_brl` -> `g_lock_lock` (53 %), Samba's own
  per-file share-mode lock (a tdb record whose waiters sleep until a
  message wakes them). The rate falls from 13.4 k pairs/s at one client to
  6.6 k at 60 with the CPUs mostly idle; the lock ring of
  `raw.bench-lock` is serial by construction. Not a candidate.
* **PARSEC dedup at 80-128 workers** (threads kept on CPUs 0-59): 1.07-1.12
  of native with kd, from the plain rwsem path (kd off 1.06-1.11);
  delegation of the `mprotect` sections changes nothing (0.99-1.01).

## 12. Three more file-system applications: log following, overlayfs copy-up, parallel unpacking (2026-11-27)

The user's request: one more file-system macro case, for diversity. Chosen
by a kd-off screening with profiles (fs2s) for a kernel lock that the
earlier cases do not have, then measured as before: fs3 (kdall43 fresh
boot: kd off with profiles at 60, 4 learning passes, kd on; allow lists of
`macro2_on.sh` plus `bench/allow/fs.txt`, which now also names
`fsnotify_insert_event`, `inotify_handle_inode_event`, `inotify_read`,
`ovl_copy_up_flags`, `ovl_copy_up_one`) and fs3n (kdnat23).
`data/fs3-runs.txt`, profiles in `data/prof-fs3/`. One run per point, 10 s.

* `logtail`: N services append 100-byte lines to their own log files in
  one directory (`append.c`) while one `tail -F` follows all of them
  through inotify, as a log shipper does.
* `ovl-chown`: a container build's `chown -R` over a lower layer: N
  `chown` processes (through `xargs`) over disjoint names of one flat
  lower directory (60 x 2000 files), a fresh overlay mount per round, all
  layers on tmpfs.
* `tar-x`: N `tar -x` of Go's test tree (3454 files, 319 directories) into
  N fresh directories of one tmpfs (CI cache restore, layer unpacking).

| application | N | native | kd off | kd on | off/native | on/native | on/off | delegated / handback / hb_region / done_in_region (on) |
|---|---|---|---|---|---|---|---|---|
| **log follower** (lines/s) | 8 / 16 / 32 / 48 / 60 | 1.68 / 1.95 / 2.08 / 2.16 / 2.01 M | 1.61 / 1.88 / 1.97 / 2.14 / 1.98 M | 1.35 / 2.27 / 3.99 / 4.24 / 4.14 M | 0.96 / 0.97 / 0.95 / 0.99 / 0.99 | 0.81 / **1.17 / 1.92 / 1.97 / 2.06** | 0.84 / 1.21 / 2.02 / 1.99 / 2.09 | 12-43 M / 0 / 0 / 0 |
| **overlayfs copy-up** (files/s) | 8 / 16 / 32 / 48 / 60 | 147 / 160 / 147 / 144 / 138 k | 182 / 273 / 299 / 303 / 296 k | 181 / 266 / 290 / 296 / 294 k | 1.24 / 1.71 / **2.04 / 2.11 / 2.15** | 1.23 / 1.66 / 1.98 / 2.05 / 2.13 | 0.97-1.00 | 6 k-1.3 M / 0 / 0 / 0 |
| parallel tar -x (files/s) | 8 / 16 / 32 / 48 / 60 | 675 / 944 / 1043 / 1073 / 1064 k | 0.97-1.00 of native | | 0.97-1.00 | 0.99-1.03 | 1.00-1.05 | 0-1.5 M / 0 |

Per-CPU lock bytes 0 of 64 after the kd-on pass; no kernel complaint.

* **Log follower: a delegation case with a new lock.** Natively 95 % of
  the time at 60 services spins in `fsnotify_insert_event`: every write()
  of every service queues an IN_MODIFY event on the follower's inotify
  group under its `notification_lock` (a spinlock; short sections on the
  group's event list, shared by all writers). kd off is at native (0.95-
  0.99); delegation runs 22-43 M sections a point without a handback and
  doubles the rate from 32 services (1.92-2.06x native). At 8 services
  delegation loses 16 % (12 M sections delegated; not looked at further).
* **overlayfs copy-up: like rsync, from the plain paths.** Natively 29 %
  OSQ on the upper directory's `i_rwsem` (`ovl_copy_up_one`) and 19 %
  spinning; kd off 2.0-2.15x native from 32 workers. Delegating the
  copy-up sections (up to 1.3 M, no handback) costs 1-3 %.
* **Parallel unpacking: not a candidate.** 73 % natively on tmpfs's
  per-superblock `stat_lock` in `shmem_get_inode` (inode accounting at
  every create), a `raw_spinlock_t`, which kdlock never delegates
  (ARCHITECTURE 8); kd is at native. The 1.5 M delegated sections are
  other locks of the create path.

## 13. Container start storm (2026-11-27, runc and crun)

The user's request: container starts, where many containers start at once
(a node starting its pods). Guest packages added with apt (no service or
unit): `runc` 1.4.0 and `crun` 1.21 (with `criu` and its libraries as
dependencies). No image is downloaded: the root is a busybox-static tree.

`ctr-runc` / `ctr-crun` (`macro2.sh`, `ctr_loop.py`): N launchers, each
starting and stopping containers one after the other for 10 s, the way a
container manager drives an OCI runtime: an overlay root per container
(shared busybox lower layer, own upper and work, mounted with mount(2) as
containerd's overlay snapshotter does), an OCI bundle with `runc spec`'s
defaults (new pid, network, ipc, uts, mount and cgroup namespaces, a cgroup
of its own, /proc /dev /sys mounted; the process runs /bin/true), `runc run`
or `crun run`, then umount(2) and removal. All on tmpfs; no failed start.
A first launcher in bash (8 processes per container besides the runtime)
spent its time in fork/exec; the Python launcher execs only the runtime.

Runs: ct1 (kdall43 fresh boot: kd off with profiles at 60, 4 learning
passes, kd on; allow lists of `macro2_on.sh` plus `fs` and the new
`bench/allow/ctr.txt`: the namespace_sem, rtnl_mutex, cgroup_mutex and
mount_lock users of the profile), ctn1 (kdnat24, the native twin).
`data/ct1-runs.txt`, profiles in `data/prof-ctr/`. Containers per second:

| runtime | N | native | kd off | kd on | off/native | on/native | delegated / handback / hb_region / done_in_region (on) |
|---|---|---|---|---|---|---|---|
| runc | 8 / 16 / 32 / 48 / 60 | 438 / 656 / 696 / 656 / 601 | 442 / 665 / 711 / 657 / 590 | 435 / 658 / 697 / 649 / 604 | 0.98-1.02 | 0.99-1.00 | 12-80 k / 7-323 / 0-3 / 0 |
| crun | 8 / 16 / 32 / 48 / 60 | 788 / 958 / 990 / 930 / 824 | 806 / 984 / 1003 / 921 / 809 | 796 / 972 / 991 / 910 / 846 | 0.98-1.03 | 0.98-1.03 | 6-47 k / 107-426 / 0-229 / 0 |

Per-CPU lock bytes 0 of 64 after the kd-on pass (handbacks with a region
open, `hb_region`, up to 229 a point); no kernel complaint.

**Not a kdlock case, although it contends on kernel locks.** Natively the
rate peaks at 32 launchers and falls 14-17 % to 60; at 60 crun spends
about 36 % of its cycles waiting for locks (OSQ 14 %, queued spinlock 13 %,
owner spinning 7 %): `namespace_sem` taken for writing by every mount and
new mount namespace (`do_lock_mount`, `path_mount`, `copy_mnt_ns`), the
per-CPU allocator's `pcpu_lock` (`free_percpu` from `delayed_free_vfsmnt`,
the mounts' per-CPU counters freed by RCU after the containers exit),
`rtnl_mutex` and `cgroup_mutex`. kd's plain paths leave the same share
(kd off at 60: `pcpu_lock` 8.8 %, of it 5.7 % from the RCU softirq; kworker
mutexes of cgroup and network namespace teardown 6.6 %; `namespace_sem`
3.4 %), and delegation reaches little of it: `pcpu_lock` is taken in
softirq context, the kworker and `namespace_sem` sections are long and
sleep, so only 6-80 k sections a point delegate, and the rate stays at
0.98-1.03 of native.
