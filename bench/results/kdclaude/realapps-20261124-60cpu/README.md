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
