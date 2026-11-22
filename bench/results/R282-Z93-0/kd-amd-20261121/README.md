# kdlock on an AMD host (2026-11-21)

The user's request: run a copy of the `kdclaude` test VM on the dual-socket AMD
machine and measure a few simple cases (will-it-scale, Psearchy) with kd
delegation ("on"), kd without the daemon ("off") and native Linux, at 1, 16,
32, 48, 64, 80 and 94 workers, two runs per point.

All rates come from inside the AMD VM. kd off and kd on ran in one boot of
`kdall26`; native ran in an earlier boot of `kdnat21` on the same VM.
Comparisons across boots and kernels are indicators only (AGENTS.md).

## 1. Machine and VM

| Item | Value |
| --- | --- |
| Host | `R282-Z93-0`, 10.176.26.38, Ubuntu 22.04.5, kernel 6.8.0-138-generic |
| CPU | 2 x AMD EPYC 7K62 48-Core (Zen 2, family 23 model 49), 48 cores per socket, **SMT off** (1 thread per core), 96 CPUs; host node 0 = CPUs 0-47, node 1 = 48-95; 252 GiB per node |
| Frequency | driver `acpi-cpufreq`, which offers only the P-states 2600000, 2100000 and 1500000 kHz. Higher clocks come only from boost (core performance boost, up to 3.3 GHz), and the hardware decides boost per load, so it cannot be held at a fixed value. **3.0 GHz therefore could not be set.** The nearest fixed setting was used: `cpufreq/boost` = 0, governor `performance`, `scaling_min_freq` = `scaling_max_freq` = 2600000 on all 96 CPUs (`setfreq.sh`). A busy loop read 2586-2600 MHz. The Intel host A runs at 2.7 GHz, so the two hosts' rates are not directly comparable. |
| QEMU | 6.2.0 (Ubuntu package), started by `run_kdvm.sh` (installed on the host as `~/kdvm/scripts/run_kdvm.sh`; adapted from A's `run_claude_vm.sh`) |
| VM | `kdamd`: `-cpu host`, `-smp 96,sockets=2,cores=48,threads=1`, `-m 480G`, two `memory-backend-ram` objects of 240G bound (`policy=bind`) to host nodes 0 and 1, guest node 0 = vCPUs 0-47, node 1 = 48-95. Each vCPU *i* is pinned to host CPU *i* (`run_kdvm.sh pin`, checked at the end: vCPU 0/47/48/95 on CPU 0/47/48/95), so each vCPU has its own physical core. Two virtio-scsi disks, user networking with ssh on host 127.0.0.1:2223, 9p share `~/kdvm/vm-shared` at `/root/host_fs` in the guest. The full command line is in `data/host-identity.txt`. |
| Guest | the `kdclaude` disks, copied with that guest powered off (section 6); guest command line `nokaslr nopvspin`; 96 CPUs, 472 GiB visible |
| Kernels | native: `7.0.0-38-kdnat21` (`virt_spin_lock_key enabled = 0`, i.e. real queued spinlocks); kd: `7.0.0-38-kdall26` #31 (counters on) |
| Guest mitigations on this CPU | Spectre v2: retpolines; RETBleed: untrained return thunk (`active return thunk: retbleed_return_thunk`); SRSO: "SMT disabled"; SSB via prctl (`data/guest-identity.txt`). On the Intel VM the return thunk is not active, so this round is the first time the translator has run with this return thunk and with retpolines patched in. |
| Other users | another user (`james`) was logged in on the host (an idle ssh session, 0% CPU) the whole time. Nothing else was running. Load average with the VM idle was 0.0-0.4. |

## 2. What was run

`amd_pass.sh` in the guest (with `WIS_N=48`, the cores per socket, for
will-it-scale's `-n` option; `WORKERS="1 16 32 48 64 80 94"`; one daemon
state file, `/root/kds_amd.json`, used by every delegated pass and not
deleted between them):

1. `kdnat21`: `skey.py` (0), then `app_grid.sh native a1 wis psearchy` and `a2`.
2. `kdall26`, one boot:
   * bench module built for the kernel, then `kdall_check.sh amd` with `ERA=0`
     (wakeups, locktorture, run_corr plain and delegated, test-ww_mutex,
     mm_stress with brk/mmap/munmap delegated);
   * `app_grid.sh off o1` and `o2`;
   * learning: `app_grid.sh on learn1` and `learn2` with `WORKERS="16 48 94"`;
   * `app_grid.sh on n1` and `n2`.
   * After the check, after every pass and (inside `app_grid.sh`) after every
     benchmark: the per-CPU lock bytes (`pcpu.py obj_stock memcg_stock`) and
     the counters (`data/amd-pcpu-passes.txt`, `data/pcpu-per-bench.txt`).

wis: 10 s per point, the seven tests lock1 mmap1 mmap2 brk1 page_fault1-3, /tmp on tmpfs.
psearchy: `pedsort -c N` over a kernel source tree, as in `appgrid-20261118-64cpu`.
Each pass took about 18 minutes.

## 3. Correctness on AMD (kdall26)

| Check | Result |
| --- | --- |
| locktorture ww_mutex, mutex, rwsem, 2 runs each, no daemon | 6/6 `SUCCESS`, Fail 0 |
| run_corr plain | 240 points, 0 failed, API 0 failed checks, 0 kernel complaints |
| run_corr delegated (kd_bench allow list) | 240 points, 0 failed, 0 kernel complaints |
| test-ww_mutex | "All ww mutex selftests passed"; the line `stress (stress_inorder_work) failed with -35` appears as it does in every earlier check on the Intel VM (`plain-20261119-64cpu/data/k*-check.out`) |
| mm_stress 16/32/64, mm sites delegated | ok |
| Kernel log (BUG, lockup, hung task, RCU stall, WARNING) over the whole kd boot | 0 |
| Fatal signals in the benchmarks | 0 in every pass |
| Per-CPU lock bytes `obj_stock`, `memcg_stock` | **0 of 96 CPUs after the check, after every pass and after every benchmark of every pass** (wis and psearchy separately; the main session had seen one `obj_stock` byte on the Intel VM after a long delegated run; it did not appear here) |
| `hb_region` / `done_in_region` | `hb_region` 0 after the check and the off passes, 20 after learn1, 133 after learn2, 470 after n1, 755 after n2 (an upper bound of handbacks with a region open, AGENTS.md); `done_in_region` 0 throughout |

Full output: `data/check-amd.out`, `data/check-amd-corr.out`, final counters
`data/amd-kdlock_stats-final.txt`.

## 4. Results

The mean of the two runs, with each run in brackets. The counters are those of
the two kd-on runs added together: delegated and handed-back sections,
`hb_region` and `done_in_region`. Raw lines are in `data/runs.txt` (format of
`app_grid.sh`); the tables are produced by `summary.py data/runs.txt`
(`data/summary.md`).

### mmap1 (ops/s)

| N | native | kd off | kd on | off/native | on/native | delegated | handback | hb_region |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 340,788 | 346,037 | 347,929 | 1.02 | 1.02 | 0 | 0 | 0 |
| 16 | 132,709 (117,406 / 148,012) | 153,700 | 150,002 | 1.16 | 1.13 | 9,657,930 | 13 | 1 |
| 32 | 122,901 (105,680 / 140,122) | 145,176 | 134,006 | 1.18 | 1.09 | 8,602,811 | 12 | 0 |
| 48 | 120,026 (101,136 / 138,916) | 144,918 | 130,638 | 1.21 | 1.09 | 8,581,774 | 10 | 0 |
| 64 | 95,902 | 186,006 | 140,925 | 1.94 | 1.47 | 9,396,984 | 131 | 127 |
| 80 | 88,994 | 177,466 | 140,458 | 1.99 | 1.58 | 9,547,579 | 141 | 138 |
| 94 | 85,378 | 169,654 | 139,246 | 1.99 | 1.63 | 9,382,834 | 125 | 122 |

### Psearchy (jobs/hour)

| N | native | kd off | kd on | off/native | on/native | delegated | handback |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 15.2 | 15.1 | 15.1 | 1.00 | 1.00 | 0 | 0 |
| 16 | 222 | 224 | 222 | 1.01 | 1.00 | 108 | 16 |
| 32 | 422 | 421 | 422 | 1.00 | 1.00 | 194 | 15 |
| 48 | 591 | 596 | 591 | 1.01 | 1.00 | 227 | 27 |
| 64 | 741 | 744 | 745 | 1.00 | 1.01 | 2,068 | 49 |
| 80 | 858 | 862 | 859 | 1.00 | 1.00 | 2,023 | 64 |
| 94 | 891 | 900 | 885 | 1.01 | 0.99 | 8,865 | 40 |

Psearchy has no contended kernel lock at these sizes (as on the Intel VM,
`paper-apps-20261120-64cpu`): all three kernels give the same rate.

### The other will-it-scale tests: ratios to native (mean of 2 runs)

| test | | 1 | 16 | 32 | 48 | 64 | 80 | 94 |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| brk1 | off/native | 0.99 | 1.17 | 1.14 | 1.16 | 2.32 | 2.11 | 2.52 |
| brk1 | on/native | 0.92 | 2.38 | 2.44 | 2.30 | 2.30 | 2.34 | 2.19 |
| mmap2 | off/native | 1.00 | 1.17 | 1.23 | 1.23 | 1.88 | 1.98 | 1.91 |
| mmap2 | on/native | 0.99 | 1.27 | 1.24 | 1.31 | 1.44 | 1.53 | 1.54 |
| lock1 | off/native | 0.99 | 1.14 | 1.19 | 1.23 | 1.10 | 1.03 | 1.01 |
| lock1 | on/native | 0.99 | 0.85 | 0.77 | 0.75 | 0.91 | 0.96 | 1.01 |
| page_fault1 | off/native | 0.93 | 1.00 | 1.04 | 1.06 | 1.03 | 0.99 | 0.96 |
| page_fault1 | on/native | 0.91 | 0.99 | 1.03 | 1.05 | 1.02 | 0.96 | 0.97 |
| page_fault2 | off/native | 0.98 | 1.10 | 1.14 | 1.12 | 1.09 | 1.09 | 1.13 |
| page_fault2 | on/native | 0.92 | 1.05 | 1.10 | 1.10 | 1.08 | 1.10 | 1.10 |
| page_fault3 | off/native | 0.99 | 1.03 | 0.98 | 0.99 | 0.99 | 0.99 | 0.98 |
| page_fault3 | on/native | 0.97 | 0.90 | 0.83 | 0.86 | 0.89 | 0.92 | 0.91 |

Delegated sections in the on runs: brk1 13-19 M per point (handback 27-107),
mmap2 10-11 M (8-58), lock1 0-2, page_fault1-3 16-90 per point (that is,
practically nothing). The absolute rates and every count are in
`data/summary.md`.

### Observations

* **mmap1, mmap2 and brk1 across both nodes (64-94 workers): kd off is the
  best column.** Without the daemon, kd is 1.9-2.5x native. With the daemon,
  mmap1 and mmap2 reach only 1.4-1.6x, about 20-25% below kd off, although 9-11 M
  sections per point are delegated with few handbacks. brk1 with the daemon is level
  with off (2.2-2.3x). Within one node (16-48 workers) brk1 with the daemon is 2.3-2.4x
  against 1.15x off; mmap1 there is 1.09-1.13x on against 1.16-1.21x off.
  On the Intel VM, delegation was ahead of off for these tests. Here, on Zen 2
  with this return thunk active, executing the delegated copies costs more. This was
  not profiled.
* **lock1 with the daemon is 0.75-0.85 of native at 16-48 workers, with
  nothing delegated**, while kd off is 1.14-1.23. With nothing delegated, the
  difference between off and on is whatever the daemon's presence changes:
  site requests, contention accounting and `offered`. It is not
  explained.
* **page_fault3 with the daemon is 0.83-0.92 at 16-94 workers** (off: 0.98-1.03),
  again with almost nothing delegated. The same applies to the smaller losses in
  page_fault2 at 16 and in brk1/page_fault1/2 at 1 worker (0.91-0.92 with the
  daemon running).
* **Native scatter:** native lock1 and mmap1 at 16-48 workers differ by 20-35%
  between a1 and a2 (for example mmap1 at 32: 105,680 vs 140,122; lock1 at 32:
  3.83 M vs 5.82 M). The first native pass is the slow one. The kd runs scatter
  much less. So the off/native and on/native ratios at 16-48 workers for
  lock1 and mmap1 have about ±15% uncertainty. More native runs would
  settle this.

## 5. Daemon and learning

The learning passes (learn1, learn2 at 16, 48, 94 workers) and both measured on
passes used `/root/kds_amd.json`. Delegated sections went from 22.8 M (after the
check, from its own daemon) to 24.3 M after learn1, 70.4 M after learn2, 177.8 M
after n1 and 281.4 M after n2. `hb_miss` grew by 22 k in learn1, 10 k in
learn2, 10 in n1 and 4 in n2, so the state had converged before the measured
passes. Final counters: `data/amd-kdlock_stats-final.txt`. The tails of the
daemon logs are in `data/kdd-tails.txt` (the full logs stay in the guest:
`/root/appgrid/kdd-{learn1,learn2,n1,n2}.log`).

## 6. Procedure, problems and deviations

* Access: password login only to install the cloud host's and A's public
  keys in `~eric/.ssh/authorized_keys` (through an `SSH_ASKPASS` helper that
  read the password from the environment; the password is not stored
  anywhere). Then a reverse tunnel from the AMD host to the cloud host's
  127.0.0.1:3335 (`tunnel.sh`, started by hand). Its key is restricted on the cloud host
  to forwarding that port.
* The repository was copied to the AMD host's `~/kdvm/vm-shared/kdlock`
  from the cloud host (rsync without `.git` and `.claude`; it is slow
  through the tunnel, about 50 MB took two attempts). The other directories in
  A's share that the guest uses (`appbench`, `lkpbench`, `kdlock-lkp`,
  `local_tmp`) were copied from A over the LAN.
* VM copy (`copy_vm.sh`, run on A): after the main session's measurement was
  in, the Intel guest was set to boot `kdall27` again (`grub-reboot`, its
  running kernel), synced and powered off. Each disk was then copied with
  `qemu-img convert` from the original (opened read-only, active layer only;
  the internal snapshots `pre-kdclaude1-boot` and `pre-kdall1-boot` were not
  copied) to `qemu-nbd` serving a fresh qcow2 on the AMD host's 127.0.0.1,
  reached through an ssh forward from A. The copy went A to AMD on the LAN and
  never through the cloud host. Root: 708 s, builds: 1271 s, at the AMD host's
  1 GbE link rate (111 MB/s). The result is 64 GB + 87 GB, and `qemu-img check`
  found no errors. The Intel VM was down from 20:22 to 20:59 UTC. It was started again with
  `run_claude_vm.sh start` and `pin`, and came back in `kdall27`
  (`ssh kd-vm uname -r` checked).
  Two false starts, both before any data was written: the first `qemu-nbd`
  call kept the ssh session open (its output was not redirected), and the
  second ran at 42 MB/s because `qemu-nbd` defaults to write-through. The
  script now redirects the output and uses `--cache=writeback`. Each time, the
  partial target file was removed and the copy started again.
* will-it-scale's `-n` (cores per socket, used for its CPU placement) is
  32 in `app_grid.sh`. It now takes `WIS_N` from the environment (default 32), and
  this round used 48.
* The worker counts and two runs per point are as planned. Nothing was skipped.
* The disk on the AMD host has 49 GB free after the copy (95% used).

## 7. Changes made to the host

All on R282-Z93-0 (10.176.26.38), with sudo, on 2026-11-21:

| Change | Why | How to undo |
| --- | --- | --- |
| `apt-get install --no-install-recommends qemu-system-x86 qemu-utils autossh numactl` (QEMU 6.2 from Ubuntu 22.04) | the host had no QEMU; autossh for the reverse tunnel; numactl for inspection | `sudo apt-get remove qemu-system-x86 qemu-utils autossh numactl` (then `sudo apt-get autoremove` for the dependencies it pulled in) |
| `usermod -aG kvm eric` | `/dev/kvm` is `root:kvm 0660` and eric was not in `kvm` | `sudo gpasswd -d eric kvm` |
| CPU frequency (`setfreq.sh`): `cpufreq/boost` 1 -> 0; on every CPU governor `performance`, `scaling_min_freq` = `scaling_max_freq` = 2600000 | fixed frequency for the measurements (section 1) | `echo 1 > /sys/devices/system/cpu/cpufreq/boost`; per CPU governor `schedutil`, `scaling_min_freq` 1500000, `scaling_max_freq` 2600000. These were the previous values, but they were recorded for CPU 0 only and the other CPUs were assumed to be the same. A host reboot also restores them. |

A crontab `@reboot` entry that started the tunnel was added and then removed
the same day, because it had not been authorized. eric has no crontab now. The
tunnel itself is started by hand with `~/kdvm/scripts/tunnel.sh`. On the cloud
host, the tunnel key was added to `/root/.ssh/authorized_keys` (restricted) and
`kd-amd`/`kd-amdvm` were added to `~/.ssh/config`.

## 8. Files

| File | Content |
| --- | --- |
| `run_kdvm.sh` | the VM's start/pin/monitor/stop script (on the host: `~/kdvm/scripts/`) |
| `setfreq.sh`, `tunnel.sh` | frequency setting (sudo), reverse tunnel |
| `copy_vm.sh` | the disk copy, run on A with the Intel guest off |
| `amd_pass.sh` | the guest driver of this round (`native` / `kd`) |
| `summary.py` | tables from `data/runs.txt` |
| `data/runs.txt` | the runs.txt lines of tags a1 a2 o1 o2 learn1 learn2 n1 n2 |
| `data/summary.md` | all tables with absolute rates and counters |
| `data/check-amd*.out` | kdall_check output |
| `data/amd-pcpu-passes.txt`, `data/pcpu-per-bench.txt` | per-CPU lock bytes and counters after each pass and benchmark |
| `data/amd-kdlock_stats-final.txt`, `data/amd-complaints-final.txt`, `data/complaints.txt` | final counters, kernel complaints, fatal signals |
| `data/amd-progress.txt`, `data/appgrid-progress.txt`, `data/amd-skey.txt` | timeline, skey on kdnat21 |
| `data/host-identity.txt`, `data/guest-identity.txt` | host lscpu, cpufreq, QEMU command line and pinning; guest lscpu and mitigations |
| `data/kdd-tails.txt` | the last lines of the daemon logs |

## 9. Psearchy with large per-thread tables (2026-11-22, stopped before kd on)

**Incomplete.** The user stopped this task while the first measured kd-on pass
was running. Missing points: kd on (`psn1`, `psn2`) at every worker count. The
1-worker point of `psn1` was killed after 11 minutes, and nothing of it was
recorded. Still present: the parameter search, native (two passes), kd off (two
passes), the native lock-wait profile, and the two learning passes with the
daemon at 16, 48 and 94 workers. These learning passes are labelled learning;
the second one ran on a converged state (`hb_miss` +0), so it is the only
delegated data. The mprotect variant (an allow list with `do_mprotect_pkey`)
was prepared but never run, and is not committed.

Request: a Psearchy configuration with large per-thread tables, whose native
curve turns over, then native, kd off and kd on there.

### 9.1 Configuration search (native, kdnat21)

pedsort runs threads (one mm; `-p` would fork). glibc is 2.43 and THP is
`madvise`. The scripts are `ps_search.sh` (tags s1-s3) and the overrides added
to `app_grid.sh`'s `b_psearchy` (`PS_M`, `PS_L`, `PS_FILES`, `PS_TEXT`, `PS_TO`,
`PS_VAR`; the defaults are unchanged, and the runs.txt line now also carries
the elapsed time). Jobs per hour at 16 / 48 / 94 workers, no `-l`:

| corpus | -m | 16 | 48 | 94 | one point lasts |
| --- | --- | ---: | ---: | ---: | --- |
| source tree (1.7 GB, 93,283 files) | 1024 | 169 | 378 | 400 | 9-21 s |
| | 2048 | 186 | 128 | 225 | 16-28 s |
| | 3072 | 166 | 94 | - | 22-38 s |
| 8 x the tree (12 GB, 93,283 files, `ps_corpus.py`) | 512 | 28.8 | 80.0 | 135.7 | 27-125 s |
| | 1024 | 28.0 | 75.6 | 115.9 | 31-129 s |
| | 2048 | 27.5 | 40.7 | 105.9 | 34-131 s |

* With the original tree a point takes only 10-40 s, most of it zeroing each
  thread's tables. The corpus was enlarged to 8 x the tree in **the same
  number of files**: each file is 8 different source files concatenated. The
  first attempt used symbolic links to 8 copies of the tree (746,264 files);
  pedsort aborted on it, because it accepts fewer than 100,000 files
  (`NFILES`). Those runs are the 6 fatal signals of tag s2. The corpus lives on
  a tmpfs in the guest (`/root/psbig-8`).
* Chosen: **`-m 2048` (the IntervalVM artifact's value), no `-l`, the 8x corpus,
  index on tmpfs, `taskset 0..N-1`**. It has the largest tables that fit at 94
  workers: about 2.5 GB per thread, 120 GB per guest node.
* **No configuration turned over on native Linux 7.0.** The total keeps
  rising up to 94 workers. With larger tables only the per-core rate drops,
  and 48 workers (all on node 0) show a knee: 60 jobs/hour, against the 76-80
  that -m 512/1024 reach there.

### 9.2 Where the time goes (native, 94 workers)

* CPU profile (`perf record -a -g` over a whole run, -m 1024, 8x corpus,
  `data/psearchy/perf-s3-*`): libc 79% (`_IO_putc` 40%, `_IO_getc` 27%: the
  locked stdio of a threaded program), pedsort 11%, kernel 9%. In the kernel,
  1.8% is `native_queued_spin_lock_slowpath` on the **lruvec lock**
  (`folio_lruvec_lock_irqsave` <- `folio_batch_move_lru` <- `folio_add_lru_vma`
  <- `do_anonymous_page`), 1.6% `lock_vma_under_rcu` (per-VMA lock), and about
  0 in `osq_lock`/rwsem slow paths.
* Lock waits (`perf lock record`, one run, -m 2048, 8x corpus, 34 s x 94
  threads, about 53 thread-minutes; `data/psearchy/lock-contention-native-94w.txt`):
  the **mmap lock** accounts for most of the waiting time, though its waiters
  sleep and so do not appear in the CPU profile:

  | lock | caller | contended | total wait | avg | max |
  | --- | --- | ---: | ---: | ---: | ---: |
  | mmap_lock (rwsem, write) | munmap | 287 | 5.3 min | 1.11 s | 3.49 s |
  | mmap_lock (rwsem, write) | mprotect (glibc growing a thread's malloc arena) | 164 | 4.6 min | 1.69 s | 3.51 s |
  | lruvec spinlock | `__folio_batch_add_and_move` | 463,155 | 1.0 min | 130 us | 0.39 ms |
  | lruvec spinlock | `folios_put_refs` | 132,797 | 4.5 s | 34 us | |
  | mmap_lock (read) | page faults falling back from the per-VMA lock | 2,169 | 4.1 s | | |
  | mmap_lock (write) | mmap | 227 | 0.16 s | | |

  About 10 thread-minutes, roughly 19% of the thread time, is spent waiting
  for the mmap lock as a writer. Each holder unmaps or changes the protection
  of large populated regions and keeps the lock for up to seconds. The
  `perf lock contention -b` (BPF) mode is not built into the guest's perf;
  the trace mode was used.

### 9.3 Results (jobs/hour; mean of 2 runs, each run in brackets)

| N | native (kdnat21) | kd off (kdall26) | off/native | kd on, learning pass 2 (1 run) | on/native |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 1.90 (1 run, 1900 s) | 1.90 (1 run) | 1.00 | missing | - |
| 16 | 27.0 (26.9 / 27.2) | 27.3 (27.4 / 27.1) | 1.01 | 26.7 | 0.99 |
| 32 | 50.5 (50.4 / 50.7) | 50.4 (50.8 / 50.0) | 1.00 | missing | - |
| 48 | 61.0 (59.9 / 62.0) | 60.4 (60.7 / 60.2) | 0.99 | 64.9 | 1.06 |
| 64 | 84.7 (85.0 / 84.3) | 84.9 (84.8 / 85.1) | 1.00 | missing | - |
| 80 | 97.6 (97.9 / 97.3) | 98.7 (98.9 / 98.6) | 1.01 | missing | - |
| 94 | 105.7 (105.9 / 105.4) | 106.8 (106.5 / 107.1) | 1.01 | 105.9 | 1.00 |

A 1-worker run takes 32 minutes, so each mode has one run there, as agreed.
Learning pass 1 gave 26.7 / 61.1 / 106.5 at 16 / 48 / 94. Per point of the
learning passes (pass 1; pass 2):

| N | delegated | handback | hb_miss | hb_region | done_in_region |
| ---: | --- | --- | --- | --- | --- |
| 16 | 2; 39 | 18; 9 | 18; 0 | 0; 0 | 0; 0 |
| 48 | 117; 134 | 30; 33 | 1; 0 | 0; 0 | 0; 0 |
| 94 | 279; 173 | 81; 56 | 0; 0 | 0; 0 | 0; 0 |

* **Nothing of substance is delegated:** at most a few hundred sections in
  a 34-135 s run. The allow list was api, torture, mm, lkp and paper. The munmap
  site (`__vm_munmap`) is allowed, but its sections end at the per-VMA lock
  exclusion: the daemon reports `handback at __vma_start_exclude_readers+0x9f`.
  The other writer site, `do_mprotect_pkey`, and the lruvec lock users
  (`folio_lruvec_lock_irqsave`) were refused as outside every list. With
  so little delegated, kd on is expected to equal kd off, and the
  points that exist agree. The 48-worker point (1.06) is within the scatter of
  native at 48 (59.9-62.0) and of the learning passes (61.1 / 64.9).
* kd off = native within 1% at every worker count.

### 9.4 Checks

Per-CPU lock bytes `obj_stock`/`memcg_stock`: 0 of 96 after every pass
(warm-up, native, off, both learning passes) and after the stop. Kernel
complaints: 0 in every pass and after the stop. Fatal signals: 0, except the
6 pedsort aborts of tag s2 (the file limit, above).
`data/psearchy/`: `runs.txt` (tags s1-s3, psw-*, psp1-2, pso1-2,
pslearn1-2), `pcpu-passes.txt`, `pcpu-per-bench.txt`, `complaints.txt`,
`progress.txt`, the profiles and `kdd-tails.txt`. Scripts: `ps_search.sh`,
`ps_corpus.py`, `amd_ps.sh`.

### 9.5 State left

The AMD VM is up and idle in `kdall26`. The pass scripts, pedsort and the daemon
were stopped; the daemon was stopped with SIGINT and saved its state to
`/root/kds_amd.json`. The corpus tmpfs `/root/psbig-8` (12 GB) and every
result stay in the guest. The guest's disks are as before (/ 52 GB free,
/mnt/kdlock-builds 42 GB free). Nothing was changed on the host; its disk had
49 GB free, and the frequency was still 2.6 GHz with boost off when checked
before the passes.
