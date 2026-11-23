# Why delegation gains, or does not, on eight benchmarks (2026-11-23)

User request: fio on one file, will-it-scale mmap1, mmap2, brk1, lock1,
Apache (one process), LevelDB 8 GB, FxMark MWRM and MRDM. All lose
throughput as cores are added; the question is why delegation helps some
and not others, and where it cannot be applied. Kernel `kdall36` (per-CPU
deny list, pinned-origin guard), one boot, one run per point.

## Runs

* `analysis.sh a1`: kd off at 1, 8, 16, 32, 48, 64 workers; three learning
  passes (16/48/64); kd on at the same counts (`data/runs.txt`,
  `data/tables.md` with `tables.py`, native = final round's kdnat21 means,
  another boot, a reference only). Per-CPU lock bytes 0 after every step,
  no kernel complaint (`data/checks.txt`).
* Profiles at 64 workers, 4 s system-wide with call chains, plus every kd
  counter over the window: kd off `data/prof/a1-p-off-*`; kd on
  `data/prof/a1-q-off-*` (`prof_daemon.sh`: one daemon published every
  site before the profiles, the scripts ran in mode "off" around it). The
  first kd-on profiles (`a1-p-on-*`) and `data/statdiff-cold.txt` are not
  valid for the mm cases: each started its own daemon, which rebuilds every
  site (40 s for 15 sites) before its images are back, and the 4 s window
  fell into that time.

## Results (on/off; native for reference)

| case | 1 | 8 | 16 | 32 | 48 | 64 | sections per session at 48-64 |
|---|---|---|---|---|---|---|---|
| lock1 | 0.99 | 1.02 | 0.99 | 1.00 | **2.72** | **3.05** | 1 500-2 900 |
| FxMark MRDM | 1.00 | 0.88 | 1.04 | 1.03 | **1.44** | **1.28** | 3 800-4 000 |
| brk1 | 1.00 | **1.49** | **1.74** | **1.57** | 1.23 | 1.18 | 2 800 |
| mmap1 | 1.00 | 0.94 | 0.96 | 1.07 | 0.93 | 0.93 | 2 |
| mmap2 | 1.00 | 0.95 | 0.92 | 0.90 | 0.91 | 0.90 | 2 |
| FxMark MWRM | 0.99 | 1.00 | 0.99 | 0.98 | 1.00 | 1.00 | 30 (80% plain) |
| LevelDB | 1.09 | 1.17 | 0.97 | 0.98 | 1.01 | 0.98 | 2 |
| Apache, one process | 1.01 | 0.97 | 0.99 | 1.00 | 0.96 | 1.00 | 2, almost nothing delegated |
| fio on one file | 0.98 | 0.99 | 0.83 | 0.99 | 0.95 | 1.00 | 0 delegated |

kd off against native (final round, other boot): mmap1 and mmap2 1.95-2.14
and 1.75-1.97 at 48-64, brk1 1.73-1.79, Apache 1.21-1.26 from 32, fio
1.22 at 48-64: the plain paths (writer stealing, NUMA eras of the rwsem)
already remove most of the cross-node cost there.

## Where delegation gains: one hot lock, short sections, deep queue

**lock1** (`files->file_lock` in `fcntl_setlk`, a spinlock; the threads
share one `files_struct`) and **MRDM** (the directory's `d_lock` in
`find_positive_dentry`, readdir of one tmpfs directory). Without delegation
96% (lock1) and 34% (MRDM) of all CPU time is in the spinlock slow path:
every acquisition moves the lock word and the protected lines (the fd
table, the directory's child list) to the next CPU, across the nodes from
48 workers on, and native drops from 10 M to 6 M operations/s there. With
delegation one combiner runs 1 500 to 4 000 queued sections in a row with
those lines in its own cache; only each waiter's packet line moves. Hence
2.7-3.1x and 1.3-1.4x, with 0-60 handbacks per 6 s point. Up to 32 workers
(one node) the spinlock stays plain (`kd_deleg_numa`: delegation mode only
with a waiter of the other node), where a hand-over costs about as much as
a delegation.

**brk1** (`mmap_lock` write in `__do_sys_brk`): 2 800 sections per session,
1.5-1.7x at 8-32 workers where kd off equals native. At 48-64 kd off is
already 1.7-1.8x native (rwsem eras keep the lock on one node at a time),
and delegation adds 1.2x on top.

## Where it does not gain

**mmap1, mmap2** (`mmap_lock` write in `vm_mmap_pgoff` and `__vm_munmap`):
2 sections per session; delegation is 0.90-0.95 of kd off.

* The sites run plain most of the time. In the profile window with every
  image published, mmap1 offered 2 400 sections and queued 4.0 M plainly;
  all 1 324 delegated sections went back at code not yet in the image
  (`hb_miss`: maple tree, page table walk and free, uprobe, rmap, shmem
  mmap callbacks), so the kernel switched the sites off (15% handed back)
  for 1-4 s at a time. These images are 54-60 k instructions and still grow
  after three learning passes; every new path is a miss, a rebuild of 3-6
  s, and a switch-off.
* When on, sessions stay short: rwsem writers park or steal instead of
  queueing (`parked`, `wr_steal`, `head_sleep`), and the rwsem eras gate
  the other node (`era_gate` 0.2 M in 4 s), so a combiner rarely finds more
  than one waiter behind it.
* At 48-64 the eras already give kd off 2x native; with nothing batched,
  the copy's own cost (bigger code, packet transfer) shows as 0.93.
* mmap2 maps a tmpfs file: more code per section (shmem mmap callbacks,
  the file's `i_mmap` tree) and more misses.

**FxMark MWRM** (rename into a shared directory; `s_vfs_rename_mutex` in
`filename_renameat2`, 97.6% of the time waiting for it in both modes): every
delegated section goes back at `d_same_name` (dentry name comparison with
`load_unaligned_zeropad`, an instruction with an exception fixup, which only
the origin may run): the rename's lookup of the new name. The site was
denied for 60 s at a time for handing back too much; 80% of the waiters
queued plainly.

**fio, one shared file** (inode `i_rwsem`, write side, in
`shmem_file_write_iter`): 0 sections delegated. The section's work is
copying the user's buffer into the page cache; the copy
(`copy_folio_from_iter_atomic`) touches user memory, which only the origin
may do (`stac`, fixups). Every section goes back at the copy; the site is
switched off and denied. Delegation cannot apply to a section whose body is
a user copy.

**LevelDB** (`mmap_lock`: mmap/munmap of table files by the table cache,
51% of the time waiting for it): munmap of touched mappings ends at the TLB
flush (`tlb_flush_mmu_tlbonly`, a frontier: invalidation and IPIs belong to
the origin's CPU), so those sections go back; with the kept downgrade they
count against the site (`vdown_hb`). The rest waits in sleeping paths
(`head_sleep` 74 k, `parked` 82 k in 4 s): readers (page faults) and
writers alternate and the holder sleeps in I/O-free but long paths, so the
queue rarely forms. 0.2-0.8 M sections delegated per point, 2 per session.

**Apache, one process**: the contended locks are `mmap_lock` (munmap with
the TLB flush, `native_flush_tlb_one_user` and
`smp_call_function_many_cond` in the profile), futexes
(`futex_wait_setup`: reads the user futex word, a frontier) and file
lookups (`d_same_name`). Nothing that would delegate is hot: 0 sections in
the profile window, 800-30 000 per point. Its gain against native (1.2x)
comes from the plain rwsem paths, not from delegation.

## Why delegation cannot be applied, in general

1. The section's work needs the origin's CPU or address space: user memory
   (copies, futex words), TLB invalidation and IPIs, MSRs. Each is a
   frontier; a section that reaches one early gains nothing (fio, futexes,
   munmap of touched memory).
2. Instructions with exception fixups (`load_unaligned_zeropad` in dentry
   name comparison): every path lookup inside a section goes back.
3. Code the image does not have yet: large mm sections reach many rarely
   taken paths, and each costs a handback, a rebuild and, above 15% of
   sections, a switch-off of the site.
4. No queue to batch: sleeping or parking waiters (rwsem writers that
   park, mutex waiters whose holder sleeps), the rwsem eras that keep the
   other node away, and spinlocks within one node (`kd_deleg_numa`).

## Rerun at 3.0 GHz with three changes (kdall37, 2026-11-23)

Host A's CPUs fixed at 3.0 GHz (was 2.7; turbo on; sampled under load
2 998 and 2 803 MHz average over all CPUs, `data3/host-freq.txt`). Native
pass on `kdnat21` (`virt_spin_lock_key` 0), kd pass on `kdall37`, each in
a fresh boot (`analysis.sh`, `DA_MODE=native`, `DA_PROF=0`;
`data3/runs.txt`, `data3/tables.md`, `data3/checks.txt`). Correctness
checks on kdall37 clean (`data3/kdall37-correctness.txt`); per-CPU lock
bytes 0, no kernel complaint.

Changes since the first run:

1. **The daemon keeps what it learned about a site it denies for a
   while.** Until now a temporary denial ("handed back too much") dropped
   the site's knowledge, and the site started from nothing when it ended.
   munmap's site was denied in the workloads that flush TLBs (LevelDB,
   Apache), and the next mmap1 measurement began with an image that missed
   on every section: the 0.97-1.00 passes of the day had 0-200 sections
   delegated and a miss per offered section; the 1.20-1.46 passes had 9 M
   delegated and almost no misses. In this run the measured pass had 32
   misses in all (929 237 after learning, 929 269 after it).
2. **TLB shootdowns run in the copy** (translator `native_flush`:
   `flush_tlb_mm_range` called natively on the executor). It flushes for
   the mm it is given from whatever CPU runs it: this CPU's TLB if it has
   the mm loaded, IPIs to the others in `mm_cpumask`, the origin's among
   them. The one hazard is an origin that waits with interrupts off and
   cannot answer: `kd_regs.wait_irqoff` (set at publication) goes to bit 1
   of `kd_cpu.pinned`, and a guard in front of the call hands the section
   back in that case. No section went back at `tlb_flush_mmu_tlbonly` in
   this run (1 400 in the first one).
3. Host at 3.0 GHz.

| case | 8 | 16 | 32 | 48 | 64 |
|---|---|---|---|---|---|
| mmap1 on/off | **1.26** | **1.24** | **1.26** | 0.99 | 0.95 |
| mmap1 on/native | 1.29 | 1.27 | 1.30 | 1.85 | 1.99 |
| mmap2 on/off | **1.23** | 1.13 | 1.08 | 0.84 | 0.86 |
| mmap2 on/native | 1.23 | 1.15 | 1.10 | 1.50 | 1.66 |
| brk1 on/off | 1.22 | **1.58** | **1.53** | 1.26 | 1.32 |
| brk1 on/native | 1.71 | 1.58 | 1.56 | 2.33 | 1.96 |
| lock1 on/off | 1.00 | 0.96 | 0.96 | **2.73** | **3.03** |
| MRDM on/off | 1.13 | 1.06 | 1.03 | **1.47** | **1.38** |
| MWRM on/off | 0.98 | 0.98 | 0.98 | 0.98 | 0.98 |
| Apache on/off | 0.97 | 1.00 | 0.97 | 0.99 | 0.96 |
| Apache on/native | 1.04 | 1.21 | 1.24 | 1.30 | 1.28 |
| LevelDB on/off | 1.11 | 0.99 | 0.99 | 1.10 | 1.03 |
| fio on/off | 0.96 | 1.02 | 0.70 | 0.97 | 0.99 |

* mmap1, mmap2 and brk1 delegate again with ~3 000 sections per session;
  on one node (8-32) mmap1 is 1.24-1.26 and brk1 1.53-1.58 of kd off. At
  48-64 the rwsem eras already give kd off 1.9-2.1x native for mmap1 and
  mmap2, and delegation stays at 0.84-0.99 of that (mmap2's file mapping is
  the longer section); against native it is 1.5-2.0x.
* Apache now delegates 30-300 k sections per point with 9-160 handbacks,
  5-7 per session, and gains nothing over kd off: its waiters are few at a
  time (parked and sleeping rwsem writers, readers in between).
* LevelDB 0.99-1.11; fio 0 sections delegated (the user copy), its 0.70 at
  32 workers is one run of a case that never delegated in it; MWRM
  unchanged (`d_same_name`).
