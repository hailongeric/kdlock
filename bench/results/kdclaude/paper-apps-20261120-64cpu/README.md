# Applications that delegation speeds up: candidates for the paper

Started 2026-11-20 in the kdclaude VM (64 vCPUs as 2 nodes of 32, 24 GiB,
host at 2.7 GHz, `nokaslr nopvspin`), driven from the cloud host. The task
(user, 2026-11-20): beyond the mmap-lock examples, find convincing
applications whose kernel locks kdlock can delegate, measured as kd with
the daemon against the native kernel; network and file systems preferred;
workload parameters may be changed until locks contend; at most five
points per case, 4, 8, 16, 32 and 60 workers; every case that shows a
speed-up is reported. Psearchy and LevelDB with the parameters others
built.

One run per point (8 s), so ratios within about 5% of 1 are not results.

## 1. Method

`cases.sh MODE TAG GROUP...` is the lkp round's `screen.sh`
(`../lkp-macro-20261119-64cpu/`) with groups added whose parameters make a
kernel lock contend, the five worker counts, a profile with call chains at
60 workers (`prof/TAG-MODE-ID.txt` and `.callers.txt`: who waits for which
lock), its own result directory (`/root/paperres`) and daemon state.

| group | what | changed against the usual run |
|---|---|---|
| `fsdir` | fs_mark, zero-length files created and removed, 4 iterations of 4000 files per thread; tmpfs, ext4 and xfs on a RAM disk | **all threads in one directory** (lkp gives each its own): the directory's `i_rwsem` is taken for write by every create and unlink |
| `apache` | httpd 2.4.62 mpm_event, one process with N threads, 64 KiB page, wrk -t64 -c100 | keep-alive (as in the application grid) and one connection per request |
| `netx` | netperf TCP_CRR and UDP_RR with N instances, memcached with N/2 threads and memtier | none |
| from `screen.sh` | perf bench epoll, fio with N jobs on one file, vm-scalability, filebench, dbench, will-it-scale, stress-ng, unixbench | none |

Passes: `run_native.sh` on the native twin; `run_kd.sh` on the kd kernel in
one boot: off, discover (empty allow list, 60 workers), two learning passes
(32 workers, 30 s per point), on. Allow lists api, torture, mm, lkp. Psearchy
through `../plain-20261119-64cpu/ivm_apps.sh` (`-m 512`).

## 2. First pass: kdnat20 and kdall23 (`5391e022`), tag p1

`data/screen.txt`, `cases_summary.py data/screen.txt p1` ->
`data/p1-summary.md`; `data/prof/`, `data/discover/`, `data/p1-on-stats.txt`.

| workload | | 4 | 8 | 16 | 32 | 60 | delegated, handbacks, hb_region |
|---|---|---|---|---|---|---|---|
| fsm1d-tmpfs | native, files/s | 2.84e+05 | 2.581e+05 | 2.63e+05 | 2.435e+05 | 2.444e+05 | |
| | off/native | 1.07 | 1.12 | 1.46 | 1.16 | 1.48 | |
| | on/native | 0.99 | 1.20 | 1.76 | 1.91 | 2.10 | 1861494, 916, 0 |
| fsm1d-ext4 | native, files/s | 8.48e+04 | 7.935e+04 | 7.302e+04 | 6.489e+04 | - | |
| | off/native | 1.04 | 1.05 | 1.07 | 1.15 | - | |
| | on/native | 1.13 | 1.16 | 1.05 | 1.11 | - | 0, 0, 0 |
| fsm1d-xfs | native, files/s | 6.024e+04 | 5.74e+04 | 5.612e+04 | 5.313e+04 | 4.803e+04 | |
| | off/native | 1.03 | 1.24 | 0.98 | 0.97 | 1.01 | |
| | on/native | 1.07 | 1.00 | 0.97 | 1.00 | 0.99 | 0, 0, 0 |
| apache-keepalive | native, req/s | 5.195e+04 | 4.956e+04 | 3.796e+04 | 3.565e+04 | 3.004e+04 | |
| | off/native | 1.00 | 1.06 | 1.18 | 1.22 | 0.76 | |
| | on/native | 1.01 | 1.09 | 1.20 | 1.22 | 0.77 | 48, 3683, 0 |
| apache-close | native, req/s | 1.884e+04 | 1.899e+04 | 1.819e+04 | 1.809e+04 | 1.683e+04 | |
| | off/native | 1.02 | 1.03 | 1.07 | 1.08 | 1.11 | |
| | on/native | 1.04 | 1.03 | 1.06 | 1.06 | 1.08 | 21867, 11244, 0 |
| netperf-TCP_CRR | native, trans/s | 1.22e+05 | 2.456e+05 | 4.806e+05 | 8.817e+05 | 1.386e+06 | |
| | off/native | 1.00 | 1.00 | 1.00 | 1.01 | 1.02 | |
| | on/native | 0.99 | 0.99 | 0.99 | 1.00 | 1.04 | 23, 0, 0 |
| memcached | native, ops/s | 2.332e+05 | 4.782e+05 | 9.576e+05 | 1.703e+06 | 1.905e+06 | |
| | off/native | 0.94 | 0.99 | 1.01 | 0.97 | 0.98 | |
| | on/native | 1.03 | 0.97 | 1.03 | 0.99 | 0.99 | 6458, 555, 0 |
| pbe-wait | native, ops/s | 1.98e+05 | 8.814e+04 | 3.982e+04 | 1.837e+04 | 8667 | |
| | off/native | 0.95 | 1.11 | 0.95 | 0.98 | 1.40 | |
| | on/native | 0.86 | 1.03 | 1.09 | 1.01 | 1.37 | 57, 0, 0 |
| pbe-ctl | native, ops/s | 1.176e+06 | 4.995e+05 | 2.316e+05 | 1.079e+05 | 3.494e+04 | |
| | off/native | 0.93 | 1.07 | 1.04 | 1.02 | 1.33 | |
| | on/native | 1.00 | 1.39 | 1.45 | 1.43 | 2.26 | 61299863, 116, 116 |
| fio-randwrite-shared | native, iops | 9.493e+05 | 9.271e+05 | 9.386e+05 | 9.515e+05 | 7.811e+05 | |
| | off/native | 0.92 | 1.12 | 1.08 | 1.08 | 1.15 | |
| | on/native | 0.87 | 1.06 | 1.06 | 1.04 | 0.97 | 267, 3248, 0 |
| vms-small-allocs | native, KB/s | 8.28e+06 | 1.585e+07 | 2.4e+07 | 2.378e+07 | 1.984e+07 | |
| | off/native | 1.01 | 1.01 | 0.88 | 1.25 | 1.46 | |
| | on/native | 1.01 | 1.00 | 1.10 | 1.47 | 2.40 | 22586691, 0, 0 |
| vms-lru-file-mmap-read-rand | native, KB/s | 5.422e+07 | 3.889e+07 | 4.353e+07 | 2.138e+07 | 1.153e+07 | |
| | off/native | 1.01 | 0.99 | 0.98 | 1.00 | 0.98 | |
| | on/native | 0.93 | 0.98 | 0.99 | 1.02 | 0.97 | 5, 0, 0 |
| vms-mmap-pread-rand-mt | native, KB/s | 5.699e+07 | 2.279e+07 | 1.01e+07 | 5.787e+06 | 3.628e+06 | |
| | off/native | 1.04 | 1.02 | 1.09 | 0.96 | 0.95 | |
| | on/native | 1.02 | 0.99 | 1.07 | 1.03 | 1.01 | 83, 5, 0 |
| dbench-ext4 | native, MB/s | 3717 | 5596 | 8533 | 1.185e+04 | 1.181e+04 | |
| | off/native | 1.00 | 1.00 | 1.03 | 0.89 | 0.96 | |
| | on/native | 0.96 | 1.05 | 1.00 | 0.94 | 0.97 | 0, 0, 0 |
| filebench-varmail | native, ops/s | 5.666e+05 | 6.494e+05 | 6.608e+05 | 6.685e+05 | 6.265e+05 | |
| | off/native | 1.05 | 1.02 | 1.02 | 1.03 | 1.01 | |
| | on/native | 0.96 | 1.00 | 1.04 | 1.00 | 0.98 | 1643325, 1938, 0 |
| filebench-webserver | native, ops/s | 6.362e+05 | 7.23e+05 | 7.223e+05 | 7.133e+05 | 6.776e+05 | |
| | off/native | 1.04 | 1.07 | 0.98 | 1.05 | 0.99 | |
| | on/native | 1.06 | 0.98 | 0.97 | 1.00 | 0.98 | 3481840, 4964, 0 |
| ub-execl | native, lps | 8057 | 1.583e+04 | 2.847e+04 | 3.179e+04 | 2.665e+04 | |
| | off/native | 1.09 | 1.07 | 0.97 | 1.04 | 1.14 | |
| | on/native | 1.07 | 1.04 | 0.92 | 1.11 | 1.65 | 63847033, 0, 0 |
| wis-unlink1 | native, ops/s | 3.407e+05 | 2.968e+05 | 3.25e+05 | 2.728e+05 | 1.859e+05 | |
| | off/native | 0.88 | 1.16 | 1.03 | 1.09 | 1.58 | |
| | on/native | 0.81 | 1.08 | 0.91 | 0.99 | 1.45 | 10161618, 4971, 0 |
| wis-fallocate1 | native, ops/s | 1.955e+06 | 2.11e+06 | 2.205e+06 | 2.125e+06 | 1.115e+06 | |
| | off/native | 0.98 | 0.98 | 0.98 | 0.97 | 1.02 | |
| | on/native | 0.97 | 0.98 | 0.96 | 0.97 | 1.79 | 54958636, 108, 0 |
| wis-open2 | native, ops/s | 2.095e+06 | 2.272e+06 | 2.285e+06 | 2.211e+06 | 1.311e+06 | |
| | off/native | 1.14 | 0.99 | 1.00 | 1.03 | 0.98 | |
| | on/native | 1.09 | 0.98 | 0.92 | 0.99 | 1.77 | 52447653, 0, 0 |
| sng-rename | native, bogo/s | 3.631e+05 | 3.812e+05 | 3.978e+05 | 3.995e+05 | 3.765e+05 | |
| | off/native | 1.03 | 1.01 | 1.01 | 0.98 | 1.01 | |
| | on/native | 1.03 | 1.00 | 0.95 | 0.98 | 0.98 | 127, 0, 0 |
| sng-shm | native, bogo/s | 1216 | 3615 | 3684 | 3708 | 3405 | |
| | off/native | 1.02 | 1.00 | 1.04 | 1.07 | 1.04 | |
| | on/native | 1.01 | 1.00 | 0.97 | 1.31 | 1.48 | 49840034, 918, 0 |
| sng-udp | native, bogo/s | 1.777e+06 | 3.578e+06 | 7.011e+06 | 1.25e+07 | 1.052e+07 | |
| | off/native | 0.98 | 1.00 | 1.00 | 1.01 | 1.02 | |
| | on/native | 1.01 | 0.97 | 0.99 | 0.99 | 1.00 | 420, 0, 0 |
| sng-fd-abuse | native, bogo/s | 1.646e+07 | 3.147e+07 | 5.258e+07 | 5.243e+07 | 4.792e+07 | |
| | off/native | 0.96 | 0.97 | 1.03 | 1.05 | 1.05 | |
| | on/native | 0.88 | 0.98 | 0.98 | 1.49 | 1.56 | 42495644, 12, 0 |
| sng-memfd | native, bogo/s | 96.33 | 326.3 | 1009 | 2382 | 2847 | |
| | off/native | 1.00 | 0.99 | 1.00 | 1.02 | 1.06 | |
| | on/native | 0.99 | 0.99 | 1.00 | 1.01 | 1.08 | 11941818, 0, 0 |
| sng-netlink-task | native, bogo/s | 7.134e+05 | 6.281e+05 | 6.044e+05 | 5.928e+05 | 5.74e+05 | |
| | off/native | 1.02 | 1.41 | 1.52 | 1.51 | 1.54 | |
| | on/native | 1.01 | 1.39 | 1.51 | 1.52 | 1.52 | 184, 0, 0 |
| sng-sockdiag | native, bogo/s | 2.936e+07 | 5.108e+07 | 7.879e+07 | 9.806e+07 | 8.611e+07 | |
| | off/native | 0.96 | 0.98 | 0.98 | 0.98 | 1.00 | |
| | on/native | 1.07 | 0.99 | 0.98 | 0.98 | 1.00 | 230, 0, 0 |
| sng-sockfd | native, bogo/s | 8.254e+05 | 1.028e+06 | 1.059e+06 | 1.061e+06 | 9.688e+05 | |
| | off/native | 0.99 | 1.00 | 1.01 | 1.00 | 1.02 | |
| | on/native | 0.95 | 0.90 | 0.85 | 0.90 | 0.99 | 15354, 70, 0 |
| sng-dirmany | native, bogo/s | 4.21e+05 | 7.235e+05 | 8.715e+05 | 9.076e+05 | 8.584e+05 | |
| | off/native | 1.03 | 1.02 | 0.99 | 0.93 | 0.95 | |
| | on/native | 1.00 | 1.02 | 0.90 | 1.07 | 1.22 | 23992887, 0, 0 |

below the bounds (off 0.93, on 0.90): apache-keepalive off 60 0.76; apache-keepalive on 60 0.77; pbe-wait on 4 0.86; fio-randwrite-shared off 4 0.92; fio-randwrite-shared on 4 0.87; vms-small-allocs off 16 0.88; dbench-ext4 off 32 0.89; wis-unlink1 off 4 0.88; wis-unlink1 on 4 0.81; sng-fd-abuse on 4 0.88; sng-sockfd on 8 0.90; sng-sockfd on 16 0.85; sng-dirmany on 16 0.90

No kernel complaint in any pass, per-CPU lock bytes 0 of 64 at the end.
Counters of the boot: 1947 M sections delegated, 1.05 M handed back,
`hb_region` (upper bound) 4699, **`done_in_region` 7426**: all at the
release of the directory lock in `path_openat()` (the daemon's log names
the place), about 0.4% of the fs_mark sections; which code leaves the
preempt count raised there is not known yet.

**Lock contention on native at 60 workers** (share of samples in lock code,
and the callers): fs_mark in one directory 81-84% (`path_openat()`, the
directory rwsem, on all three file systems); epoll wait and ctl 85%; fio on
one file 84% (inode rwsem); vm-scalability mmap-pread-rand-mt 95%
(`__filemap_add_folio()` under readahead: the page cache tree lock; its
rate falls from 57 M at 4 workers to 3.6 M at 60), lru-file-mmap-read-rand
61% (LRU lock), small-allocs 72% (mmap lock); will-it-scale fallocate1 and
open2 97% (tmpfs quota lock; `alloc_fd()` and `file_close_fd()`), unlink1
84%; unixbench execl 66% (`vma_prepare()`, `i_mmap_rwsem`); stress-ng
sockfd 92% (`unix_add_edges()`, `unix_del_edges()`), sockdiag 88%,
netlink-task 85%, fd-abuse 74%, dirmany 87%, shm 88%, memfd 55%. No kernel
lock contention: netperf TCP_CRR 7%, memcached 6%, stress-ng udp 6%,
Apache keep-alive 9%; Apache with one connection per request 46% but in
`__inet_hash_connect()`, the client's port search (client and server share
the VM); filebench 87-89% in the futex hash bucket lock (its own mutexes);
dbench on ext4 24% (jbd2).

**Ahead with the daemon** (on/native at 60 workers 1.2 or more): fs_mark in
one tmpfs directory 2.10 (1.76 at 16, 1.91 at 32: also within one node),
epoll ctl 2.26, vm-scalability small-allocs 2.40, fallocate1 1.79, open2
1.77, execl 1.65, stress-ng fd-abuse 1.56, shm 1.48, dirmany 1.22; without
the daemon already: netlink-task 1.52, unlink1 1.45-1.58, epoll wait 1.37.

**Not ahead**: fs_mark on ext4 and xfs (1.0-1.16; the same site, but the
journalled create path was not learned in two passes and the site was
switched off again and again: nothing delegated in the measured pass);
the vm-scalability file mmap reads (the tree lock is in no allow list);
netperf, memcached, stress-ng udp, sockdiag; stress-ng sockfd 0.85-0.99;
filebench, dbench, fio on one file 0.94-1.06.

**Psearchy** with `-m 512` (IntervalVM runs `-m 2048`, which needs 1.5 GB
per thread; 24 GiB allow 512 MB at 32 threads): native 53.3, 102.0, 159.1,
223.2 jobs per hour at 4, 8, 16, 32 threads; kd off 1.00, 1.00, 1.04, 0.98
and kd on 0.99, 1.00, 1.01, 0.99 of that, about a hundred sections
delegated in a run (`data/psearchy-runs.txt`). The mmap lock is not
contended at this size.

**Apache at 60 threads: 0.76 without and 0.77 with the daemon** (1.18-1.22
at 16-32). Not the workload: kdall23's parking of writers began in some
runs and not in others (`../plain-20261119-64cpu/README.md`); fixed in
kdall24, section 3.

## 3. Second pass: kdall24 (`32b786c2`), tags p2, p2x and fc1

`run_kd2.sh` in one boot of kdall24: the 20 cases that contend on native
(`set2.sh`), off, two learning passes, a third for fs_mark (60 s), on with
the allow lists as before; then (tag p2x) with `bench/allow/paper.txt`
added, two learning passes and "on" for the cases it is for. Native is the
first pass's (kdnat20; kdnat21 has the same native code).
`data/p2-summary.md`:

| case | | 4 | 8 | 16 | 32 | 60 | delegated, handbacks, done_in_region |
|---|---|---|---|---|---|---|---|
| fsm1d-tmpfs | off/native | 1.04 | 1.39 | 1.46 | 1.53 | 1.52 | |
| | on/native | 0.91 | 1.06 | 1.31 | 1.39 | 1.32 | 1627563, 249307, 0 |
| fsm1d-ext4 | off/native | 1.26 | 1.19 | 1.20 | 1.16 | - | |
| | on/native | 1.11 | 1.02 | 1.19 | 1.13 | - | 0, 0, 0 |
| fsm1d-xfs | off/native | 1.25 | 1.02 | 1.20 | 1.03 | 1.01 | |
| | on/native | 1.22 | 1.05 | 1.18 | 1.05 | 1.01 | 0, 542, 0 |
| apache-keepalive | off/native | 1.01 | 1.02 | 1.21 | 1.25 | 1.31 | |
| | on/native | 0.98 | 1.07 | 1.20 | 1.21 | 1.25 | 36, 3604, 0 |
| pbe-wait | off/native | 0.92 | 0.95 | 1.05 | 1.05 | 1.43 | |
| | on/native | 0.98 | 1.01 | 1.02 | 1.03 | 1.42 | 69, 0, 0 |
| pbe-ctl | off/native | 0.93 | 1.03 | 1.04 | 1.03 | 1.33 | |
| | on/native | 0.96 | 1.36 | 1.45 | 1.47 | 2.27 | 61245608, 188, 0 |
| fio-randwrite-shared | off/native | 1.11 | 1.12 | 1.10 | 1.06 | 1.00 | |
| | on/native | 1.10 | 1.11 | 1.10 | 1.06 | 1.17 | 363, 3178, 0 |
| vms-small-allocs | off/native | 1.01 | 1.01 | 0.89 | 1.26 | 1.52 | |
| | on/native | 1.01 | 1.00 | 1.09 | 1.50 | 2.37 | 22626051, 0, 0 |
| vms-lru-file-mmap-read-rand | off/native | 1.04 | 0.99 | 1.02 | 1.01 | 1.00 | |
| | on/native | 0.94 | 0.98 | 0.99 | 1.01 | 0.98 | 5, 0, 0 |
| vms-mmap-pread-rand-mt | off/native | 1.02 | 1.01 | 1.09 | 1.15 | 1.05 | |
| | on/native | 0.98 | 1.01 | 1.07 | 0.96 | 1.01 | 0, 94, 0 |
| ub-execl | off/native | 1.06 | 1.05 | 0.94 | 1.04 | 1.09 | |
| | on/native | 1.05 | 1.01 | 0.89 | 1.10 | 1.66 | 62211357, 26, 0 |
| wis-unlink1 | off/native | 0.88 | 1.17 | 1.04 | 1.10 | 1.58 | |
| | on/native | 0.97 | 1.07 | 0.91 | 0.99 | 1.45 | 8028779, 19575, 0 |
| wis-fallocate1 | off/native | 0.99 | 0.98 | 0.99 | 0.97 | 1.05 | |
| | on/native | 0.99 | 0.98 | 0.98 | 0.98 | 1.79 | 55188182, 80, 0 |
| wis-open2 | off/native | 1.00 | 1.01 | 0.91 | 1.00 | 1.00 | |
| | on/native | 1.08 | 0.97 | 1.01 | 0.99 | 1.83 | 54267062, 0, 0 |
| sng-shm | off/native | 1.03 | 1.01 | 1.03 | 1.07 | 1.02 | |
| | on/native | 1.05 | 1.01 | 0.98 | 1.31 | 1.49 | 49879382, 932, 5221 |
| sng-fd-abuse | off/native | 0.89 | 0.99 | 1.02 | 1.07 | 1.06 | |
| | on/native | 1.06 | 1.01 | 1.01 | 1.50 | 1.56 | 42450906, 14, 0 |
| sng-memfd | off/native | 1.00 | 1.00 | 1.00 | 1.02 | 1.09 | |
| | on/native | 0.99 | 0.99 | 1.00 | 1.02 | 1.10 | 12373784, 0, 0 |
| sng-netlink-task | off/native | 1.03 | 1.44 | 1.49 | 1.50 | 1.53 | |
| | on/native | 1.04 | 1.44 | 1.48 | 1.45 | 1.50 | 158, 0, 0 |
| sng-sockfd | off/native | 0.99 | 1.00 | 1.00 | 0.99 | 0.97 | |
| | on/native | 0.93 | 0.86 | 0.86 | 0.95 | 0.96 | 3780, 60, 0 |
| sng-dirmany | off/native | 1.01 | 1.02 | 0.94 | 0.96 | 0.96 | |
| | on/native | 1.00 | 1.02 | 0.89 | 1.00 | 1.14 | 19545287, 2, 0 |

No kernel complaint, per-CPU lock bytes 0 of 64 after either part.

- The cases of the first pass repeat: epoll ctl 2.27 at 60 workers (2.26),
  small-allocs 2.37 (2.40), open2 1.83 (1.77), fallocate1 1.79 (1.79),
  execl 1.66 (1.65), fd-abuse 1.56 (1.56), shm 1.49 (1.48).
- Apache at 60 threads 1.31 without and 1.25 with the daemon (kdall24's
  fix of the parking).
- **fs_mark in one tmpfs directory came out at 1.32 at 60 workers** in this
  pass (2.10 in the first): 13% of its sections were handed back for
  translation misses in the maple tree's split and rebalance functions
  (the directory's offset tree), which the learning passes had not all
  reached, and 13% is under the 15% at which a site is switched off.
  `fsm_conv.sh` (tag fc1, `data/fc1.txt`) lets one daemon session run the
  case until three runs in a row have no miss and then measures, twice
  each, with and without the daemon in the same boot: 0-8 misses per run
  from the first run on (the state had the functions by then), and

  | workers | 4 | 8 | 16 | 32 | 60 |
  |---|---|---|---|---|---|
  | on / native | 1.02 | 1.20 | 1.77 | 1.89 | 1.90 |
  | off / native | 1.02 | 1.40 | 1.45 | 1.54 | 1.31 |

  which is the first pass again. The case's rate with the daemon depends
  on the learning having converged; a site with 5-15% of misses left is
  neither served nor switched off.
- **fs_mark on ext4 and xfs is not delegated.** The site is the same, but
  on xfs every section is handed back at `xfs_dir_lookup()` (it takes the
  inode lock, a sleeping lock) and on ext4 the journal makes the create
  path sleep; the site account switches the site off. 1.0-1.2 of native,
  from the kd rwsem itself.

**With `bench/allow/paper.txt`** (the page cache tree lock:
`__filemap_add_folio`, `__remove_mapping`; the unix garbage collector lock:
`unix_add_edges`, `unix_del_edges`), on / native at 4, 8, 16, 32, 60
workers:

| case | without paper.txt | with it | delegated, handbacks |
|---|---|---|---|
| vm-scalability mmap-pread-rand-mt | 0.98, 1.01, 1.07, 0.96, 1.01 | 1.02, 1.02, 1.07, **1.85**, **1.63** | 179.7 M, 75 |
| stress-ng sockfd | 0.93, 0.86, 0.86, 0.95, 0.96 | 0.95, 0.79, 0.96, **1.58**, **1.84** | 76.9 M, 72 |
| vm-scalability lru-file-mmap-read-rand | 0.94, 0.98, 0.99, 1.01, 0.98 | 0.79, 0.96, 0.96, 1.01, 0.98 | 0.18 M, 0 |

mmap-pread-rand-mt (threads reading one big file at random through one
mapping; readahead adds pages to the page cache and reclaim removes them,
both under the file's tree lock; 95% of native's samples are in that lock
and its rate falls to a sixteenth from 4 to 60 workers) is the strongest
new case: 1.85 at 32 workers, inside one node. `done_in_region` was
593 126 in this part (0.3% of the sections), reported at the release of
the tree lock in `__remove_mapping()`; section 4.

## 4. Sections that complete inside a region

`done_in_region` was 7426 in the first pass, 7852 in the second (5221 of
them in stress-ng shm, the rest at the directory lock in `path_openat()`)
and 593 126 with paper.txt (at `__remove_mapping()`). By the project's
rules a run with that counter above zero may have moved a per-CPU region
to another CPU, so the new allow list entries could not stay on that.

kdall25 reports the state with each such completion (`region_check.sh`,
`data/done-in-region.txt`): at `__remove_mapping+0x109`, the release of
`i_lock`, "preempt count +1, interrupts on" on the executor that completes
the section. That is a section whose contended inner lock (the tree lock
under `i_lock`) was taken over by another combiner: the lock's increment
and the unlock's decrement run on different executors. Each executor hands
its own difference on in the packet (`pc_delta`) and the origin resumes
with the sum, which is right; the test looked at the completing executor
alone. (Had the origin's count been off by one in 150 000 sections, the
kernel would have reported it at the next schedule; no run has a
complaint.)

kdall26 counts a completion only for the outermost section and by the sum
over all executors, which is what the counter is documented to mean (the
origin resumes inside something: an inner lock still held, or an open
region). The same three cases, three passes at 32 workers: **0 in 268 M
delegated sections**, no kernel complaint, per-CPU lock bytes 0 of 64,
`hb_region` (upper bound) 905; mmap-pread-rand-mt at 7.1, 10.3 and 11.0 M
KB/s in the three passes (native 5.79 M: 1.78-1.90 once learned).

So the entries of `bench/allow/paper.txt` stay.

## 5. The cases that show a speed-up

`final_table.py data` -> `data/final-table.md`: kd with the daemon over
native (kdall24 over kdnat20; p2, p2x for the two cases of paper.txt, fc1
for fs_mark on tmpfs), and kd without the daemon over native under it. One
run per point (fc1: mean of 2).

| case | | 4 | 8 | 16 | 32 | 60 |
|---|---|---|---|---|---|---|
| vms-small-allocs | on/native | 1.01 | 1.00 | 1.09 | 1.50 | 2.37 |
| | off/native | 1.01 | 1.01 | 0.89 | 1.26 | 1.52 |
| pbe-ctl | on/native | 0.96 | 1.36 | 1.45 | 1.47 | 2.27 |
| | off/native | 0.93 | 1.03 | 1.04 | 1.03 | 1.33 |
| fsm1d-tmpfs | on/native | 1.02 | 1.20 | 1.77 | 1.89 | 1.90 |
| | off/native | 1.02 | 1.40 | 1.45 | 1.54 | 1.31 |
| vms-mmap-pread-rand-mt | on/native | 1.02 | 1.02 | 1.07 | 1.85 | 1.63 |
| | off/native | 1.02 | 1.01 | 1.09 | 1.15 | 1.05 |
| sng-sockfd | on/native | 0.95 | 0.79 | 0.96 | 1.58 | 1.84 |
| | off/native | 0.99 | 1.00 | 1.00 | 0.99 | 0.97 |
| wis-open2 | on/native | 1.08 | 0.97 | 1.01 | 0.99 | 1.83 |
| | off/native | 1.00 | 1.01 | 0.91 | 1.00 | 1.00 |
| wis-fallocate1 | on/native | 0.99 | 0.98 | 0.98 | 0.98 | 1.79 |
| | off/native | 0.99 | 0.98 | 0.99 | 0.97 | 1.05 |
| ub-execl | on/native | 1.05 | 1.01 | 0.89 | 1.10 | 1.66 |
| | off/native | 1.06 | 1.05 | 0.94 | 1.04 | 1.09 |
| sng-fd-abuse | on/native | 1.06 | 1.01 | 1.01 | 1.50 | 1.56 |
| | off/native | 0.89 | 0.99 | 1.02 | 1.07 | 1.06 |
| sng-netlink-task | on/native | 1.04 | 1.44 | 1.48 | 1.45 | 1.50 |
| | off/native | 1.03 | 1.44 | 1.49 | 1.50 | 1.53 |
| sng-shm | on/native | 1.05 | 1.01 | 0.98 | 1.31 | 1.49 |
| | off/native | 1.03 | 1.01 | 1.03 | 1.07 | 1.02 |
| wis-unlink1 | on/native | 0.97 | 1.07 | 0.91 | 0.99 | 1.45 |
| | off/native | 0.88 | 1.17 | 1.04 | 1.10 | 1.58 |
| pbe-wait | on/native | 0.98 | 1.01 | 1.02 | 1.03 | 1.42 |
| | off/native | 0.92 | 0.95 | 1.05 | 1.05 | 1.43 |
| apache-keepalive | on/native | 0.98 | 1.07 | 1.20 | 1.21 | 1.25 |
| | off/native | 1.01 | 1.02 | 1.21 | 1.25 | 1.31 |
| fsm1d-xfs | on/native | 1.22 | 1.05 | 1.18 | 1.05 | 1.01 |
| | off/native | 1.25 | 1.02 | 1.20 | 1.03 | 1.01 |

under 1.2 at every count: fsm1d-ext4 (1.19), fio-randwrite-shared (1.17), sng-dirmany (1.14), sng-memfd (1.10), vms-lru-file-mmap-read-rand (1.01)

From the application grid on kdall23 against kdnat18
(`../plain-20261119-64cpu/README.md` section 12; workers 4, 16, 32, 48,
60): will-it-scale mmap1 1.18, 1.30, 1.33, 1.84, 1.88; brk1 1.20, 1.66,
1.62, 2.28, 2.18; mmap2 1.12, 1.12, 1.09, 1.54, 1.50; Apache with one
process 1.07, 1.13, 1.21, 1.24, 1.26; LevelDB readrandom in the IntervalVM
configuration (8 GB database, table cache thrashing; workers 4, 8, 16, 32,
60) 1.05, 1.05, 1.08, 1.05, 1.06.

By area:

- **File systems and page cache**: reading one file through mmap from many
  threads (1.85 at 32 workers); creating and removing files in one tmpfs
  directory (1.8-1.9 from 16 workers); open and close of files in threads
  (fd table lock, 1.83), fallocate on tmpfs (quota lock, 1.79), unlink
  (1.45), all at 60 workers; fio writing one file 1.06-1.17 (the kd rwsem;
  not delegable, its sections copy user memory).
- **Network**: epoll ctl on one epoll instance (1.4 from 8 workers, 2.3 at
  60); file descriptors passed over unix sockets (1.6-1.8 from 32
  workers); generic netlink (taskstats) 1.5 from 8 workers, by the kd
  mutex itself; Apache 1.2-1.3 (the mmap lock). netperf, memcached and
  UDP do not contend on a kernel lock here.
- **Memory**: small mmaps (vm-scalability small-allocs 2.4), mmap1, brk1.
- **Processes**: execl 1.66 (`i_mmap_rwsem`), fd-abuse, shm.

Limits to state with them: most gains appear at 60 workers, across the two
NUMA nodes; within one node (16 and 32 workers) only epoll ctl, fs_mark on
tmpfs, mmap-pread-rand-mt, sockfd at 32, small-allocs at 32, netlink-task,
mmap1 and brk1 are ahead. The numbers with the daemon assume a converged
learning state (section 3). Psearchy shows no contention at the size that
fits (section 2); LevelDB in the IntervalVM configuration gains 5-8%.

