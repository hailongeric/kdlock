# Handoff: state of the work and what comes next (2026-11-19)

Written when the work moved from 380G10 to the cloud host (96.44.157.161,
`/root/kdlock`) so that a new session can continue without the previous
one's context. Machines and access: [../MACHINES.md](../MACHINES.md). Rules:
[../AGENTS.md](../AGENTS.md). This file is a snapshot; the guides and the
result READMEs it points to are the maintained record.

## 1. Where things are

* **Source of truth:** `/root/kdlock` on the cloud host, a copy of 380G10's
  repository including `.git` (every branch, tag and `refs/archive/*`).
  `master` = this commit (it follows `a61af664`). The copy on 380G10 is
  frozen; do not edit it.
* **Remote:** `origin` is `github.com/hailongeric/kdlock`; nothing was
  pushed there by these sessions. Pushing needs the user's word.
* **Worktrees:** `git worktree list` shows about 117 entries with paths on
  380G10 (`/tmp/...`, `kdlock-main`, `.claude/worktrees/lkp-macro`). They do
  not exist on the cloud host; their branches are all in the refs. Leave the
  entries (AGENTS.md forbids pruning without the user).
* **Other branches worth knowing:**
  * `lkp-macro` (`338989d9`, 10 commits on top of an older master): a
    second session's study of lkp-tests workloads as kdlock macro
    benchmarks (`bench/results/kdclaude/lkp-macro-20261118-64cpu/` on that
    branch: analysis, plan, screening on kdall10/kdnat9, an allow list from
    the discover pass). Not merged. That session found the per-CPU lock
    byte failure independently. It planned to redo its delegated lkp runs,
    with a native baseline in the same boot, on a kernel carrying both
    fixes of section 3: that is `kdall13`.
  * `main` (`8309b0a0`) has diverged from `master` (an older line of work,
    "original main"); `master` is the maintained branch.
* **VM state at the handoff:** booted into `7.0.0-38-kdall13` (one-shot);
  GRUB's default stays `kdlock1`. The guest has kdall1-7, kdall9-13 (with
  kdall11d/11e) and kdnat1-6, kdnat8-9 installed (BUILD_AND_TEST.md table). Nothing is running there.

## 2. How work is done (from the cloud host)

1. Edit and commit in `/root/kdlock`.
2. Sync to A while the VM is idle (MACHINES.md has the rsync lines).
3. In the VM (`ssh kd-vm`, guest shell is **zsh**: run anything with word
   splitting as a bash script):
   * kernel: `bash /root/host_fs/kdlock/bench/vm/buildk.sh kdallNN out3`
     (about 10-20 min; output ends with `BUILDK_DONE`), then
     `grub-reboot 'gnulinux-advanced-aa0bde06-47f6-4049-aaaf-13d052e53961>gnulinux-7.0.0-38-kdallNN-advanced-aa0bde06-47f6-4049-aaaf-13d052e53961' && sync && reboot`.
     `grub-reboot` must come before `sync`, or a forced restart boots
     kdlock1.
   * bench module for the booted kernel: copy `bench` and `include` to
     `/root/kdb` and `make -C /mnt/kdlock-builds/kda/out3 M=/root/kdb/bench
     modules`, `insmod kd_bench.ko` (`/dev/kdbench`).
   * daemon: `cd /root/host_fs/kdlock/jit && setsid nohup
     /root/kdvenv/bin/python -u kd_daemon.py --state FILE --allow LIST -v >
     LOG 2>&1 < /dev/null &`, stop with `kill -INT`. Allow lists:
     `bench/allow/{api,torture,mm,kd_bench}.txt`. **A daemon that exits
     leaves its images loaded**: to compare translators in one boot drop
     the previous daemon's sites first
     (`bench/results/kdclaude/appgrid-20261118-64cpu/drop_sites.py STATE`).
     A fresh state file needs warm-up passes until misses stop
     (`fix_ab.sh` does it); a reused one converges at once.
   * helpers: `bench/vm/dis.sh SYM START END` (disassembly of the kdall
     vmlinux), `bench/vm/kdsym.py ADDR...` (addresses to symbol+offset),
     `jit/kd_dryrun.py FUNC...` (build images without loading; prints the
     per-CPU frontiers and region counts).
4. A hung guest: on A, set `grub-reboot` first if the guest still answers,
   then `echo quit | nc -U -N /tmp/qemu-claude-monitor.sock`,
   `~/vm/qemu-scripts/run_claude_vm.sh start`, then `pin`.
   `bench/results/kdclaude/appgrid-20261118-64cpu/drivers/repro_drive.sh`
   does all of it for a reproduction (`KERNEL=`, `CYCLES=`).
5. Before measuring: the host CPU frequency on A is fixed at 2.8 GHz (3.0
   on 2026-11-23-24, 2.7 before; the user's requests: with all 64 CPUs busy
   the clock fell below 3.0) with
   turbo on (`/sys/devices/system/cpu/intel_pstate/no_turbo` = 0,
   `scaling_min_freq` = `scaling_max_freq` = 2800000); it does not survive a
   host reboot, so check it. `sync` in the guest before anything that may
   take it down (a panic once left freshly built `.ko` files empty).
   TCLock's spinlock with more than one worker per CPU panics the guest;
   `run_oversub.py` skips it.

## 3. What was done in the last sessions (2026-11-17 to 2026-11-19)

* **Whole kernel against native** (`kdall-native-20261117-64cpu`,
  `787264dc`): mmap1 at 64 threads 2.06x native with delegation; plain-mode
  analysis; mutex plain-mode rules (`f9d7c9fe`), rwsem era bound
  (`2cf73c74`), `KD_QF_WOKEN` (`0eb98634`).
* **Full grid on kdall10/kdnat9** (`appgrid-20261118-64cpu`, `5baeb07f`,
  `8564d29d`): nano c01/c08 of every family at 1-8 and 12-64 workers with
  TCLock; will-it-scale (without the project's own variants); FxMark,
  Psearchy, Metis, LevelDB as TCLock runs them; Apache in the process
  mode of the interval-skiplist paper. Across nodes kd is ahead of native in
  every nano profile (1.14-5.53 delegated); mmap1 1.61-2.18 and brk1
  1.88-2.85 at 36-64 with delegation, Apache single process 1.28-1.41;
  losses in page_fault1/3 at 1-32 threads, page_fault2, LevelDB readrandom
  at 64 (README sections 3-4).
* **Two failures found in that grid and fixed** (README section 8):
  1. `a26a8578`: a delegated munmap with the kept downgrade left the mmap
     lock write-held, and Apache's exiting workers hung. Cause: after a
     resumed nested acquisition `kd_exec_one()` kept the other combiner's
     verdict, so a later miss looked like a completion. Release assertions
     added in `kd_rwsem.c`. Fixed: 20/20 Apache cycles clean.
  2. `3a909d50`: a handback inside a per-CPU local trylock region left the
     executor's lock byte set (memcg `obj_stock`, 57 of 64 CPUs after brk1).
     The translator now walks per-CPU regions (TRANSLATOR.md section 3a):
     own-function exits make the identity read a frontier, deeper exits stay
     flagged (`KD_X_REGION`) and are counted when taken with the region open
     (`hb_region`); region code is decoded fully so regions do not miss;
     `max_insns` default 250000. Fixed: 0 of 64 bytes after every delegated
     workload; in one boot the previous translator set 46 of 64.
  * `a61af664`: verification data and scripts; an in-boot A/B on kdall13 of
    kd off, the new translator and the previous one (both converged): new/old
    mmap1 1.03, brk1 1.14-1.24, mmap2 0.91-1.01, page_fault1 0.99-1.04 (the
    old column includes its own per-CPU damage). Correctness on kdall13:
    locktorture 6/6, run_corr plain and delegated 442 points 0 failed,
    test-ww_mutex, mm_stress 16/32/64, 0 kernel complaints.

* **Plain paths against the real native locks, and the handback policy**
  (2026-11-19/20, `bench/results/kdclaude/plain-20261119-64cpu/`, the
  user's task list of 2026-11-19):
  * The native twins up to kdnat10 ran test-and-set spinlocks (no
    `CONFIG_PARAVIRT_SPINLOCKS`, so `virt_spin_lock_key` stayed on in the
    guest). Every earlier "native" column is against those; the READMEs of
    those rounds say so at the top. kdnat11 and later are right
    (`python3 /root/skey.py virt_spin_lock_key` in the guest must print 0).
  * Changes, each measured in one boot (README sections 2-10): the clobber
    entries removed; rwsem write stealing; rwlock direct take and sampled
    era measurements; spinlock delegation mode only with a waiter of another
    node; no successor prefetch; the slow path takes the lock word from the
    failed fast path; rwsem writers park when readers stay long and 6 or
    more writers wait; a handback after a kept downgrade counts against the
    site, retry after 1-4 s. `kd_vdown` stays 1.
  * kdall21 against its twin kdnat18 (README section 11, reduced grid, one
    run per point): without the daemon every point at 0.93 of native or
    above, with it at 0.90 or above; correctness clean.
  * Psearchy and LevelDB: why the published stock curves turn over, with
    sources (`psearchy-leveldb-published-curves.md` there) and the
    IntervalVM configurations measured (README section 8).

* **lkp-tests, second round, reduced** (2026-11-20,
  `bench/results/kdclaude/lkp-macro-20261119-64cpu/` sections 6-8):
  native screening on kdnat18 at 64 workers (143 candidates of 451
  points), kd off / discover / learn / on for them on kdall21, and a macro
  set of 16 workloads at five worker counts. Ahead with delegation after
  proper learning: epoll ctl (2.4 at 48-64 workers), vm-scalability
  small-allocs (2.6), fallocate1, open2, unixbench execl, stress-ng
  fd-abuse and shm (1.5-1.8). At parity: filebench and sysbench threads
  (futex hash bucket lock), dbench on ext4, vm-scalability file mmap reads.
  Its section 8 lists what it left open; first of them **learning that is
  too slow for short runs**. (A SIGSYS kill in stress-ng seccomp that
  seemed to need the daemon is the stressor's own race when a run ends: 2
  in 150 short runs on the native kernel as well, section 6.4.)
  A native pass run in the boot in which a stuck pass had been killed gave
  wrong rates; measure only in a fresh boot after killing a workload.

* **Applications that delegation speeds up, for the paper** (2026-11-20/21,
  `bench/results/kdclaude/paper-apps-20261120-64cpu/`, its section 5 has
  the table; user request: on/native, network and file systems, 4-60
  workers). Ahead with the daemon: one file read at random through mmap
  1.85 at 32 workers (page cache tree lock, `bench/allow/paper.txt`),
  fs_mark in one tmpfs directory 1.8-1.9 from 16 workers, epoll ctl 2.3,
  vm-scalability small-allocs 2.4, unix fd passing 1.8, open2 and
  fallocate1 1.8, execl 1.7, plus mmap1, brk1, Apache from the grid.
  Not: netperf, memcached, UDP (no kernel lock contention), filebench
  (futex), ext4 and xfs metadata (the create path sleeps), Psearchy at the
  size that fits.
* **Kernel since the lkp round** (`../plain-20261119-64cpu` README section
  12): rwsem write handover without shared lines and `kd_rw_era_press` 190
  (fio on one file 0.85 -> 1.1-1.2 of native without the daemon; mmap1 and
  brk1 across the nodes kept at 1.9-2.0), site account at 15% handed back,
  report budgets given back, parked writers sampled (Apache at 60 threads),
  `done_in_region` counted by the section's sum. The seccomp SIGSYS and the
  page_fault2 segfault were the test programs' own races.

## 4. What is next, in order

00000000000. **kdall43 (2026-11-26): hot locks stay hot** (`kd_deleg_cool` 64,
   `kd_deleg_sticky` 1, commit 05e03769): SQLite readers 1.39 / 1.73 / 1.33
   at 16 / 32 / 48 processes over kdall42's rule, lock1 1.07-1.14, nano
   short sections unchanged or better; `analysis-20261125-60cpu` 9.5.
   Macro candidates from the user's list (section 10 there): filebench
   webserver/varmail/webproxy 1.17-1.57x native at 32-60 threads, Exim
   1.12-1.30x (from kd's plain rwsem path; delegation of its spool
   directory sections costs 9-11 %); Metis wc/hist, AFL, PHP-FPM, mergerfs,
   nginx proxy cache, git checkout, vips: no delegable lock limit. Guest
   packages added with apt (services disabled): php-fpm 8.5,
   exim4-daemon-light 4.99.1, mergerfs 2.40.2, afl++ 4.33c,
   golang-1.26-src, libvips-tools 8.18, g++-11, gettext. PARSEC 3.0
   (allowed by the user) is in the guest at `/root/parsec-3.0`, dedup and
   vips built with GCC 11 (portability changes in section 10 there): dedup
   on the mmap lock in `mprotect`, 1.11x native at 60 from the plain path,
   delegation neutral; vips user-space bound. Neither is a candidate.
   File-system candidates (section 11 there; samba, samba-testsuite and
   cifs-utils added with apt, services disabled): **rsync `--link-dest`
   snapshots into one directory 1.5-2.0x native** from kd's plain
   rwsem/spinlock paths; delegating its `filename_linkat` sections
   (`bench/allow/fs.txt`) loses 7-22 % of that, not from writer parking
   or era sessions (`rsync_ab.sh`), cause open. dbench (ext4: jbd2;
   tmpfs: none), Samba byte-range locks (Samba's own g_lock) and dedup at
   80-128 workers (1.07-1.12x from the plain path): no delegation gain.
   More (section 12 there, 2026-11-27): **a log follower (`tail -F`
   over N appending services) 1.9-2.1x native with delegation** from 32
   services (inotify `notification_lock`, `fsnotify_insert_event`, 0
   handbacks; 0.81 at 8); **overlayfs copy-up (`chown` through a fresh
   overlay) 2.0-2.15x native** from kd's plain paths; parallel `tar -x`
   into tmpfs stays at native (tmpfs `stat_lock`, a raw spinlock).
   **Nano with a non-critical section** (2026-11-27, kernel `kdnat24` =
   native twin of kdall43, `bench/results/kdclaude/nano-ncs-20261127-60cpu/`,
   `run_grid.py --profiles ncs`): Native peaks at 3-4 workers and falls to
   0.38-0.67 of its peak at 60; kd equals Native while plain (up to 6-8
   workers) and delegates from 16: 2.4-9.6x Native and 1.5-4.2x TCLock at
   60. Two cache lines per section (`*_c02_ncs`): Native peaks at 4
   (5.4 Mops), kd 2.3-4.2x Native at 60. Open: rwlock writers stop
   delegating at 16 workers (and at 48 with `kd_deleg_cool` 64) when the
   combiner empties the queue every session and each empty queue counts
   as a shallow sample; `kd_adapt` 0 gives 3.5 instead of 1.35 Mops at 16
   (README "Follow-up" there).
   **Classic shape** (2026-11-30, `*_cls`, `run_grid.py --profiles
   classic`; `run_nano.py --post-rand` new): Native peaks at 8-12 and
   falls; kd 2.3-8.3x Native and 1.5-2.3x TCLock at 60 workers. Open: with
   non-critical sections of 3-5 us kd's sessions drain the queue (30-50 %
   plain) and NUMA order churns (sessions of 50 sections across nodes).
   **A file's lock list as a nano layout** (2026-11-30, `--layout
   ranges`, OFD-like: 16 fixed ranges, queries, own insert/remove under
   one exclusive lock; `*_rg_p<K>`): with K > 0 Native has the classic
   shape and kd is 1.8-4.8x Native at 60; back-to-back (K = 0) Native's
   mutex and rwsem stay ahead of kd on one node (the releasing task
   re-takes the lock at once).
   **Settled nano benchmark** (2026-11-30, the user's choice: file lock
   list, K = 1024; `ncs_final.sh` fin1 on `kdnat25` = native twin with
   `kd_prefetch` and `kd_deleg_sticky_depth`): Native, kd, TCLock,
   ShflLock (all four families now: `tclock_backend` TCLOCK_SHFL, AQM /
   RW-AQS / RWAQM; CNA has a spinlock only) at 1-64 workers and 80-128
   oversubscribed; kd at 64 workers 2.0-4.5x Native, 1.4-2.6x TCLock;
   latency (`run_nano.py --latency`), cache lines per operation,
   ablation (prefetch 1.3-1.7x on one node, NUMA order 1.7-1.8x across).
   Open: kd 6-26 % below Native at 8 workers (switch to delegation; no
   setting removes it without a loss elsewhere; rwlock's is its plain
   writer path), ShflLock's mutex ahead of kd at 40-64 workers (stealing,
   p99 262 us). **`kd_batch` default 1024 since 2026-12-01** (the user's
   choice; kdnat26, run fin2): one node unchanged, across nodes spin and
   rwlock -7-9 %, the latency bound 2-4x lower (spin p99.9 at 64 workers
   238 us instead of 508, at or below TCLock). kdall44 (the kd source with
   `kd_prefetch`, `kd_deleg_sticky_depth` and `kd_batch` 1024) was built
   on 2026-12-01 (`out3`).
   **Metis wrmem with every lock user allowed** (2026-12-01,
   `bench/results/kdclaude/metis-20261201-64cpu/`): still no speed-up.
   Its kernel lock time (13% of thread time at 64 workers) is the mmap
   lock: page faults that fall back from the per-VMA lock (11%, shared,
   not delegable) queue behind `mmap()` writers that merge into the heap
   VMA and must wait for the faults in it inside their section
   (`__vma_start_exclude_readers`: `call schedule`), so every delegated
   mmap section hands back there and the deny list takes the site out;
   the zone lock delegates without effect. The earlier "not in the allow
   list" explanation was wrong for the mmap site (it was in `mm.txt`).
   **Micro benchmarks for the paper** (2026-12-01,
   `bench/results/kdclaude/micro-select-20261201-64cpu/`): pool of 400
   real-API and lkp micro cases, selection by native lock share at 64
   workers; native screening, kd screening and native curves done; kd
   curves stopped for the Metis task and rerun; a lock-time measurement
   that includes sleeping waits (u4: 140 cases at 50%) done.
   **2026-12-01/02, three changes from this work:** (1) the daemon denied
   sites that were still learning (reports of the replaced image counted
   as "complete, switched off in a row") and built the site that missed
   most last; fixed (`ac959c33`, TRANSLATOR.md). (2) The kd-on pass of the
   micro curves **hung the guest** (CPUs 0 and 1 spinning with interrupts
   off on their timer base and kfree_rcu locks, held by no running task;
   about 10 000 sections per pass had been handed back with a per-CPU
   region open inside `kvfree_call_rcu()` at `__mod_timer()`):
   `micro-select-20261201-64cpu` README section 5, evidence in its
   `data/hang/`; exact chain not established. (3) The user's choice of
   the conservative fix: every exit inside a per-CPU region makes its start
   a frontier (`pcpu_near_depth` null, `pcpu_ind_exits` true, `b624c2bd`):
   no region-open handback since (rc1), at the cost of most mm sites'
   delegation (brk, mmap2, munmap, unlink, epoll ctl); a finer policy that
   recovers them is open. **Reduced micro set for the paper (2026-12-02,
   the user's choice):** CPU lock share >= 90%, native 64-thread throughput
   at most half its peak, one case per lock: nine cases, 1.58x native at 64
   workers (1.74x with lock1 and mmap1 added at the user's request);
   `micro-select-20261201-64cpu` sections 9-11. will-it-scale is measured
   without address-space randomisation since then (`screen.sh` NORAND):
   brk1's two rates were layouts whose maple tree needs spanning stores in
   every brk, not kd (`brk-kdon-20261202-64cpu`).
   **kdall45 (2026-12-02, ABI 9): user copies run in the copy of a
   sleepable-class section** (`3ef6ceee`; TRANSLATOR.md has the mechanism
   and the argument, `pipe-deleg-20261202-64cpu` the checks): a fault the
   native kernel would handle sends the section back at the faulting
   instruction (restart stubs, `kd_user_fault_restarts()`, counter
   `user_restart`); `rdpkru` and an AC-setting `popfq` are guarded,
   `wrpkru` is a frontier. Standard check clean, 129 forced-fault runs ok,
   3.9 M restarts in the stress. The pipe mutex no longer loses (0.76 ->
   1.01-1.08 of kd off). `fdget_pos` and `shmem_file_write_iter` are out
   of the allow lists (the user's decision): their sections now complete
   in the copy and lose 7-23%. The daemon also works with ABI 8 kernels.
   The reduced micro set is being measured again on kdall45 (f1).
   The guest also has a second session's untracked work
   (`futex-guard-control/`, `jit-cold-control/` under bench/results):
   not this session's, left alone.
   **Container start storm** (2026-11-27, `analysis-20261125-60cpu` 13;
   runc 1.4 and crun 1.21 added with apt, no units): kd at 0.98-1.03 of
   native. The contention (36 % at 60 crun launchers) is `namespace_sem`,
   `pcpu_lock` from the RCU softirq freeing mounts' per-CPU counters, and
   kworker mutexes of cgroup/netns teardown: softirq context or long
   sleeping sections.

0000000000. **Baselines (2026-11-26).** TCLock on kernel lock objects: kernel
   `kdtc1` (native locks, `CONFIG_KDLOCK_API`; `kd_api_tc` makes
   `files_struct.file_lock` and `file_lock_context.flc_lock` use the
   original TCLock spinlock through `bench/tcglue`). TCLock panics the
   guest when a section sleeps (`expand_files`) and when a waiter's CPU has
   another task (`__schedule` on its shared per-CPU stack), so it is
   measured only up to 32 threads; its rwsem/mutex ports cannot serve
   kernel objects. ShflLock's spinlock is a fourth nano backend
   (`shfllock`). Results and the classes nano/micro/macro:
   `bench/results/kdclaude/analysis-20261125-60cpu/` section 9. **Open,
   next:** kd's adaptive mode leaves SQLite-like locks in plain mode too
   often; `kd_adapt=0` gives SQLite +41-80 % at 16-32 processes (level with
   TCLock) and lock1 +59 % at 8, but is not a general setting (section
   9.4): keep a hot lock in delegation mode instead.

000000000. **kdall42 (2026-11-25): quick re-entry into delegation**
   (`kd_deleg_rehot`, commit 22282c80): a spinlock loses its mode whenever
   its queue drains; a lock that delegated within 10 ms now re-enters on its
   first deep sample. SQLite readers +7-23 % at 16-48 processes, lock1
   +8-12 % at 16-32, the other delegated cases unchanged (in-boot A/B);
   nano spin lists +13-51 % at 8-32 workers on the native twin `kdnat23`
   (kd now ahead of TCLock at 8 workers). Open: below 8 workers kd does not
   delegate (entry depth 6) and TCLock leads on 8-node lists; FxMark MWUM
   and MWRM delegate but lose 3-13 % (long sections on the caller's own
   entries).
   Analysis of nano against TCLock, of the applications, and a screening
   of further applications: `bench/results/kdclaude/analysis-20261125-60cpu/`.
   Guest packages added with apt at the user's permission (same procedure
   as below, services disabled): `ripgrep` 15.1.0, `caddy` 2.6.2
   (`caddy.service` and `caddy-api.service` disabled, inactive).
   **Guest memory:** FxMark MWCM on an unbounded tmpfs filled the 24 GiB
   guest with inodes and ran it out of memory (sshd OOM-killed, VM
   restarted through the QEMU monitor); bound such tmpfs mounts
   (`newapps2.sh`: 4 GiB, 1 M inodes).

00000000. **Guest packages installed for real applications (2026-11-25, the
   user's permission):** `mariadb-server` 11.8.6, `nginx` 1.28.3, `sysbench`
   1.0.20, `sqlite3` 3.46.1 with apt in the kdclaude VM, with a temporary
   `policy-rc.d` so nothing started during installation; afterwards
   `systemctl disable --now mariadb nginx` (their service and socket units
   are disabled, none runs at boot). The drivers start them by hand:
   `bench/results/kdclaude/realapps-20261124-60cpu/servers.sh` (MariaDB runs
   as the mysql user from a tmpfs at `/var/lib/mariadb/bench`, socket
   `/run/mysqld/bench.sock`: its AppArmor profile allows only those paths
   and no setuid/dac_override for a root mariadbd).

0000000. **Preliminary confirmed version (the user, 2026-11-24): kdall41.**
   kdall40 plus delegated rwsem sessions that keep their node's era
   (`kd_rw_era_session`): mmap1/mmap2/brk1 at 48-60 workers 1.17-1.21 over
   kdall40's sessions, one node unchanged
   (`bench/results/kdclaude/numa-mm-20261124-64cpu/`, which also explains
   why delegation lost across nodes: stretched RCU grace periods). Tools:
   `bench/vm/ksample.c` (profiles without perturbing delegation),
   `rcu_lat.c`, `kd_daemon.py --image-map`. Next (user): nano benchmarks
   with linked-list sections, native/kd/TCLock, all four locks
   (`nano-list-20261124-60cpu/`).

000000. **State on 2026-11-24 evening: kdall40.** Spinlocks delegate on
   high contention alone (`kd_deleg_numa` 0, the user's decision); the copy
   runs zero-padded loads and, behind a guard at each `stac`, atomic user
   accesses and futex words (TRANSLATOR.md). Results:
   `bench/results/kdclaude/trend-20261124-60cpu/` (why native falls at 60
   workers, per case), `useraccess-20261124-60cpu/` (futex 1.7x at 48-60),
   `extable-20261124-64cpu/`. Points are at 1 8 16 32 48 60 workers (not
   64). New cases: `app_grid.sh udp` and `futex`. **An A/B of two
   configurations in one boot must start each delegated run from a kernel
   without images** (`bench/vm/kd_drop_sites.py`): a daemon leaves its
   images published, and the next one runs them for sites it does not
   publish. `perf record -a` makes mm sections hand back
   (`perf_event_mmap`), so kd-on profiles of the mm cases are not usable.
   Open for the user: mmap1/mmap2 lose to the rwsem eras at 48-60
   (0.84-0.95), MWRM loses 4-6 % on one node; LevelDB and Apache have no
   dominant kernel lock.

00000. **Zero-padded loads in the copy (2026-11-24, kdall38).** Images carry
   exception-table entries for `load_unaligned_zeropad()` copies (the only
   CPU- and task-independent fixup type; audit and checks in
   `bench/results/kdclaude/extable-20261124-64cpu/`). Correct (`spin_zp`:
   every delegated section fixed up in the copy, 0 mismatches). MWRM now
   delegates its rename sections: 0.95-0.97 of handing back on one node,
   1.03-1.07 across nodes (one-boot A/B). Open: whether long sleepable
   sections like this should delegate on one node (the user's call);
   translator setting `zeropad_loads` false restores the old behaviour.
   Host A runs at 3.0 GHz since 2026-11-23.

0000. **Per-CPU accesses on the waiter's CPU: tried and parked (2026-11-23).**
   Branch `pcpu-waiter` (`refs/archive/kdclaude-pcpu-waiter-20261123`),
   results `bench/results/kdclaude/pcpu-waiter-20261123-64cpu/`. master
   keeps the executor's %gs with the identity substitution; the user's
   direction is to extend the per-CPU variables that handling covers.

000. **A per-CPU lock byte left set (found 2026-11-22; repaired in kdall31,
   2026-11-23, `kd_lockbyte_repair()`, final-20261121-64cpu README section 8;
   other per-CPU locks than obj_stock/memcg_stock are not covered):** an unlearned indirect call inside the `obj_stock`
   region (`drain_obj_stock` calling `obj_cgroup_release` for a dying
   cgroup) hands the section back with the region open, and the executor's
   `obj_stock` byte stays set. Twice in about 20 hours of delegated runs.
   Cause, evidence and the three ways to close it:
   `bench/results/kdclaude/final-20261121-64cpu/README.md` section 3a. The
   kernel reports every such handback (`KD_X_OPEN`, `kdall28`/`kdall29`);
   `region_scan.sh` there samples the bytes during a run. Read the bytes
   after every delegated run until this is closed.

00. **Learning** is the weak part of the delegated numbers: a rare path
   that the learning runs did not reach leaves a site at 5-15% of misses,
   where it is neither served nor switched off (fs_mark on tmpfs: 1.32
   instead of 1.9 of native); a rebuild of a large image takes 3-8 s; the
   state file is per kernel build. Measure with a converged state and say
   so.
0. **Left from the plain-path round:** lock1 at 16 threads scatters around
   0.91-1.03 of native between rounds and boots (not explained; the other
   thread counts are at 0.93-1.05); page_fault2 at 60 threads with the
   daemon is at 0.84-0.90 with only about 35 sections delegated (not
   looked at); Apache with the daemon is 3-7% below Apache without it; the
   nano grid, FxMark, Metis and Psearchy have not been rerun on
   kdall21/kdnat18. From the lkp round (its README section 8): slow
   learning, fio on one file at 0.82-0.90
   without delegation (inode rwsem writers), brk1's half-handed-back site,
   `done_in_region` in stress-ng shm.

1. **Rerun the measurement grid on kdall13: done 2026-11-19**
   (`bench/results/kdclaude/appgrid-20261119-64cpu/`, round g2: kdall13
   and its native twin `kdnat10`, 14 worker counts and one round at the
   user's request). No kernel complaint, no fatal signal, the per-CPU lock
   bytes at 0 of 64 after every benchmark of kd on, Apache's default
   configuration measurable with `kd_vdown=1`. Its open points: brk1 at 2
   workers (1.6 M in both kd modes, 1.0 M native), FxMark MRDM on below
   off at 48-56 workers with nothing delegated.
2. **`hb_region` precision.** It is an upper bound (684 in the A/B's new
   mode with no damage): an inner lock held at a flagged exit counts too.
   Separating the two (for example the translator also recording the region
   level expected at each flagged exit) would let a run state "0 region
   exits" instead of "no visible damage".
3. **Per-CPU limits** (TRANSLATOR.md 3a): far exits are not proven
   unreachable; reporting paths are stepped over by name (`_REPORT`); the
   balanced-callee and helper rules are structural, not value-based.
   Options: let the daemon turn a region start into a frontier when the
   kernel reports a `KD_X_REGION` handback (adaptive), or a narrow return
   value correlation for trylock helpers. Images grew (mm sites 45-65 k
   instructions); measure build time and whether `pcpu_walk_depth` 3 keeps
   the bytes clean.
4. **lkp-macro**: the branch is merged into `master` (2026-11-19). Its
   second round, `bench/results/kdclaude/lkp-macro-20261119-64cpu/`, adds
   the applications and file systems the first one left out and repeats
   the measurements on kdnat10 and kdall13; its README section 5 has the
   state.
5. **Open losses** from the grid (page_fault1/3 at 1-32 threads,
   page_fault2, LevelDB readrandom at 64, Apache single process without
   delegation at 36-64): profiled and fixed in the plain-path round
   (section 3).
6. **Whole-kernel steps** (AGENTS.md goal): images that follow runtime text
   patching (step 2), then delegation lock user by lock user from allow
   lists (step 4). Step 3 (per-CPU classification) now has the region
   analysis above.

## 5. Things that cost time before

* zsh in the guest: `echo ====` fails, unmatched globs abort, `$var` does
  not split.
* `pgrep`/`ps` can block on a process whose mmap lock is stuck (they read
  `/proc/PID/cmdline`); use `/proc/*/comm` and `/proc/*/stat`.
  `pkill -f` matches the ssh command line that runs it.
* Long waits: poll with a loop in the background, never a long foreground
  sleep; a remote timeout does not prove the remote command ended.
* tracefs kprobes refuse kd functions (notrace); a small module counting
  calls was used instead.
* The guest's apt goes through a proxy that blocks it; fetch `.deb` files
  elsewhere with URLs from `apt-get --print-uris`.
* capstone decodes the kernel's WARN `ud1` (`67 48 0f b9 3a`) one byte
  short; the translator's region walk accounts for it (`_ud1_end`).
