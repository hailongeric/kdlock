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
