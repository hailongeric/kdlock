# Real applications (2026-11-24, kdall41, 60 CPUs)

The user asked (2026-11-24) for real applications rather than workload
generators. Applications already in the guest (nothing downloaded; installing
server software with apt would add system services, which needs the user's
permission): the Linux kernel build, git, zstd, xz, memcached (and from
earlier rounds LevelDB, Apache, PostgreSQL, Metis).

## Screening, kd off (`realapps.sh off r1`, `data/runs.txt`)

| application | 8 | 32 | 60 workers | |
|---|---|---|---|---|
| kernel build (make -jN vmlinux, defconfig, tmpfs) | 17.5 | 50.3 | 67.3 builds/h | scales; 41 % of the time in user code |
| xz -TN -0 of the kernel tree's tar | 268 | 1018 | 1627 MB/s | scales |
| zstd -TN -3 | 1951 | 2411 | 2180 MB/s | flat from 8 (zstd's job dispatch; about 1 s per run) |
| git grep --threads=N over the packed tree | 2566 | 2917 | 2566 per hour | flat: git's own work queue |
| git status (preload index) | 34 229 | 34 005 | 35 007 per hour | 0.1 s per run |

None of them waits on a kernel lock; kdlock has nothing to accelerate.

## memcached serving UDP (`mcudp.sh`, `mcudp_on.sh`)

memcached 1.6.39 with `-U` (TCP off) serves UDP from one socket that it
dup()s for every worker thread; N workers pinned to CPUs 0..N-1, load from
`bench/mc_udp_client.c` (16 threads on CPUs 48-63, 16 gets in flight each,
10 000 keys of 32 bytes; every get hit, no loss above 16 workers).

| memcached workers | 4 | 8 | 16 | 24 | 32 | 40 | 48 |
|---|---|---|---|---|---|---|---|
| gets/s, kd off | 413 k | 311 k | 200 k | 58 k | 36 k | 27 k | 20 k |
| gets/s, kd on (net allow list) | 376 k | 315 k | 199 k | 58 k | 36 k | 26 k | 21 k |
| gets/s, kd on, `__wake_up_sync_key` allowed too | | 334 k | | 58 k | | | 20 k |

A real application that collapses 20x on a kernel lock. At 48 workers 75-86
% of all cycles wait in `spin_lock_irqsave` of the server socket's wait queue
(`data/mcudp-48-lock-callers.txt`): every request that arrives
(`sock_def_readable`, 43 %) and every reply memcached sends (`sock_wfree` ->
write-space wakeup, 43 %) wakes the wait queue, which walks one epoll entry
per worker under the lock (a thundering herd). kdlock delegates only
waiters in task context: the receive side runs in the loopback's softirq,
whose callers never offer a section and, as queue heads, start no session.
With the wakeup site allowed, 8 workers delegate 1.76 M sections without a
handback (+7 %); at 24-48 workers 45-59 sections. Delegation in softirq
context would be a new design (a continuation of an interrupted context).

**Again on kdall43 against its native twin kdnat23 (2026-11-26,
`data/mu1-runs.txt`; kdall43 in a fresh boot, kd on with the net allow
list and `__wake_up_sync_key`, two learning passes):**

| memcached workers | 4 | 8 | 16 | 24 | 32 | 40 | 48 |
|---|---|---|---|---|---|---|---|
| native (kdnat23) | 386 k | 307 k | 195 k | 58.6 k | 36.1 k | 27.5 k | 20.4 k |
| kd off | 392 k | 317 k | 204 k | 57.8 k | 36.2 k | 27.3 k | 20.6 k |
| kd on | 395 k | 331 k | 203 k | 57.3 k | 35.7 k | 26.9 k | 20.0 k |
| kd on / native | 1.03 | 1.08 | 1.04 | 0.98 | 0.99 | 0.98 | 0.98 |
| delegated sections (on) | 0 | 1.74 M | 865 k | 105 | 54 | 160 | 62 |

No handback in the measured pass. The collapse (19x from 4 to 48 workers)
is the same on the native kernel; kdlock gains only where it can
delegate the task-context side (8-16 workers), not where the collapse is,
because there the wait-queue lock is taken from softirq context.

## Servers installed with apt (2026-11-25, `servers.sh`, `servers_on.sh`, `sq_ab.sh`)

MariaDB 11.8 (sysbench 1.0.20 OLTP: point_select, read_write; 8 tables of
100 000 rows; data on tmpfs, no flush at commit), nginx 1.28 (a 64 KiB file,
`open_file_cache off`, wrk -t64 -c100 as for Apache) and SQLite 3.46 (N
processes, each its own connection to one database file in rollback-journal
mode, point selects by random key; every statement is a read transaction
that takes and releases a shared fcntl lock on the file). Native on
`kdnat22`, kd off and on on `kdall41`, 10 s per point.

**SQLite: the one that collapses on a lock kdlock delegates.** At 60
processes 97 % of kd off's cycles wait in the spinlock of the file's lock
list (`posix_lock_inode`, `flc_lock`, through `fcntl(F_SETLK)`): every
reader adds and removes its shared lock in a list that holds the others'.
Two rounds each (native in its own boot):

| processes | 1 | 8 | 16 | 32 | 48 | 60 |
|---|---|---|---|---|---|---|
| native | 143 k / 143 k | 458 k / 481 k | 352 k / 365 k | 249 k / 251 k | 148 k / 151 k | 128 k / 129 k |
| kd off | 181 k / 180 k | 452 k / 474 k | 345 k / 355 k | 243 k / 250 k | 145 k / 149 k | 127 k / 129 k |
| kd on | 182 k / 181 k | 489 k / 485 k | 384 k / 381 k | 293 k / 293 k | 291 k / 291 k | 429 k / 430 k |
| **kd on / native** | **1.27** | **1.04** | **1.07** | **1.17** | **1.95** | **3.35** |

kd on delegated 1.5-10.8 M sections a point with no handback, 39-113 per
session (s1). One process runs faster on kdall41 than on the native twin
(181 k against 143 k, both modes); the other points of kd off match
native within 3 %.

**MariaDB: scales, no kernel lock.** point_select 37 k -> 2.08 M
transactions/s from 1 to 60 connections, read_write 1.0 k -> 44 k; native,
kd off and kd on within 3 % of each other at every point; 55-82 % of the
time in user code.

**nginx: not a kdlock case, and unstable in this VM.** Its workers are
processes (the user-access guard hands their futex and socket sections back,
`hb_user`; kd on delegated nothing), and at 60 workers single runs land at
about 0.62 M or about 2.1 M requests per second, on the native twin as on
kdall41, independent of what ran before; under `perf record` every run was
fast. The cause was not found; nginx results are left out.

