# Metis wrmem with every lock user allowed: why it is not delegated (2026-12-01)

The user's question (2026-12-01): Metis (wrmem, the TCLock and IntervalVM
workload) showed kernel lock contention, but kdlock did not delegate it.
The earlier explanation was that its critical sections were not in the
allow list. Now every lock user is allowed: is there room for a speed-up,
and if it still does not delegate, or hands back too much, why? The case is
meant for the paper, so the reasons are traced to the instruction.

Kernels: `kdall44` (every lock a kdlock; `kd_batch` 1024) and its native
twin `kdnat26`; addresses are fixed (`nokaslr`). Metis is IntervalVM's copy
(`/root/appbench/ivm/metis`), `wrmem -p N` with the default input under
`taskset 0..N-1`, wall time, as `../appgrid-20261118-64cpu/app_grid.sh`.
kd and native are different kernels and boots; kd off and kd on are in one
boot.

| run | kernel, boot | script | what |
|---|---|---|---|
| m1 | kdall44, fresh | `metis_kd.sh` | kd off at 1-64 workers (two rounds); discover (empty allow list); 16 learning runs with **every lock user allowed** (`bench/allow/all.txt`, a new state, the automatic deny list on); kd on at 1-64 (two rounds); a ksample profile |
| m1n | kdnat26, fresh | `metis_native.sh` | native at 1-64 (two rounds); a profile with call chains at 64 (`perf record -a -g`, whole run) |
| m2n | kdnat26, same boot | `metis_native2.sh` | lock time over a whole run at 64 (`lockwait2.bt`), the rwsem slow paths by semaphore and stack (`rwsemwait.bt`), the mmap lock's takers and the memory system calls (`mmapcallers2.bt`) |
| m2 | kdall44, fresh | `metis_ab.sh` | at 64 and 63 workers, three runs each: kd off; kd on with m1's learned state and the daemon pinned to CPU 63 (its CPU time per run); the daemon stopped; the disassembly and source at the handback |

The first bpftrace scripts (m1n) did not attach: the guest kernels have no
BTF, and bpftrace 0.25 needs it for tracepoint arguments. The m2n scripts
use kprobe arguments and tracepoints without arguments.

Data: `data/m1`, `data/m1n`, `data/m2n`, `data/m2` (summaries, daemon logs
`kdd.log`, profiles, the disassembly `data/m2/dis.txt`, the source
`data/m2/src-mmap_lock.c.txt`, the sites named from System.map
`data/m2/sites.txt`); tables `metis_tables.py data m1 m1n`.

## 1. Rates

Wall time in seconds (mean of two runs; 1 worker one run):

| N | native | kd off | kd on (m1) | on/off |
|---|---|---|---|---|
| 1 | 72.28 | 76.38 | 72.53 | 1.05 |
| 8 | 14.07 | 14.30 | 13.94 | 1.03 |
| 16 | 9.51 | 9.57 | 9.33 | 1.03 |
| 32 | 7.51 | 7.64 | 7.49 | 1.02 |
| 48 | 6.47 | 6.42 | 6.41 | 1.00 |
| 64 | 6.17 | 6.05 | **7.53** | **0.80** |

m2, the same kernel in a fresh boot, at 64 and 63 workers (three runs each):

| step | 64 workers | 63 workers | daemon CPU per run | sections delegated per run | handed back per run |
|---|---|---|---|---|---|
| kd off | 7.20, 5.97, 5.99 | 6.00, 6.03, 6.03 | - | 0 | 0 |
| kd on, m1's state, daemon on CPU 63 | 6.02, 6.01, 6.01 | 5.99, 6.01, 6.01 | 10-20 ms | 358 k | 74 |
| daemon stopped | 6.00, 6.08, 5.98 | 6.03, 6.02, 6.02 | - | 0 | 0 |

(The first run after the boot, 7.20 s, is the slow one of kd off.) Metis
scales from 72 s to 6.2 s (11.7x at 64 workers) natively. kd off is 0.98-1.02
of native at 8-64 workers (0.95 at 1 worker, one run), and kd on with a converged state is level with kd off. **There
is no speed-up, with every lock user allowed.** m1's loss at 64 workers is
section 5.

## 2. Where native Metis waits (m1n, m2n; 64 workers, one run of 6.24 s = 399.5 thread-seconds)

* The CPUs are busy about 41% of the run (profile samples over all CPUs);
  most busy time is Metis' own code (`values_insert`, `pch_insert_kv`,
  `bsearch_eq`, its allocator and a spinning barrier, `mthread_entry`).
* Kernel lock spinning, 8.7% of the busy samples (perf, NMI-based, so it
  also sees spinning with interrupts off): `_raw_spin_lock` 4.7% from
  `do_anonymous_page` (page table locks), and
  `native_queued_spin_lock_slowpath` 4.0%, of which 3.4% is the
  `wait_lock` of an rwsem taken by `rwsem_down_read_slowpath` from
  `lock_mm_and_find_vma`; the rest of the spinlock slow path, the page
  allocator's zone lock included, is under 0.6%.
* Time asleep in lock waits (contention tracepoints and the scheduler):
  38.2 s, 9.6% of thread time, 347 k sleeps of 110 us on average.
* **Nearly all of it is one rwsem, the process's `mmap_lock`** (one address
  for every slow path, `rwsemwait.bt`):

| waiters | from | waits | time in the slow path | share of thread time | typical wait |
|---|---|---|---|---|---|
| readers | page faults that did not get the per-VMA lock: `lock_mm_and_find_vma` (`do_user_addr_fault`) | 341 755 | 44.1 s | 11.0% | 64-256 us |
| writers | `mmap()`: `vm_mmap_pgoff` | 28 773 | 5.9 s | 1.5% | 128-512 us |

* wrmem calls `mmap` 32 517 times per run (5 200/s; `munmap` 60,
  `madvise` 126, `brk` 1): its allocator grows the heap in small steps,
  and 88% of those calls wait for the mmap lock.

## 3. What kd does with every lock user allowed (m1, m2)

The discover pass (an empty allow list) found one contended lock user that
queued deep enough to ask for an image: `vm_mmap_pgoff+0xe7`, the write
side of the mmap lock in `mmap()`. With every lock user allowed the daemon
built images for four sites (`data/m2/sites.txt`):

| site | lock | image | what happened |
|---|---|---|---|
| `vm_mmap_pgoff+0xe7` | `mmap_lock`, write | 52 800-56 200 instructions (330 KiB) | **every delegated section handed back** (m1: 260-530 sessions per run at 48-64 workers, 0 sections completed); switched off by the kernel after 256 handbacks, again and again; in m2 denied by the daemon after three switch-offs in a row |
| `get_page_from_freelist+0x4e4`, `__rmqueue_pcplist+0x283`, `free_pcppages_bulk+0x39` | the page allocator's `zone->lock` | 44 600, 4 800, 1 400 instructions | delegated: 300-460 k sections per run at 63-64 workers, 14 per session, 0.01-0.1% handed back (at `__mod_zone_page_state+0x12`: a per-CPU statistics update in a section whose task was pinned to its CPU before it took the lock, frontier "pinned") |

The rwsem readers, the larger part of the waiting, are not delegable by
design: they hold the lock shared, and kd admits them in reader phases
behind a writer (`rd_behind` 450-660 k per run at 64 workers in every
kd mode); there is no exclusive section to run for them.

## 4. Why the mmap sections cannot be delegated: the writer waits for page faults inside its section

Of the 2 422 handbacks the daemon logged in m1 (its reports are sampled per
site), 2 418 are at the same instruction, `__vma_start_exclude_readers+0x9f`,
exit kind 6 (a frontier: an instruction or callee only the origin task may
run). The disassembly (`data/m2/dis.txt`):

```
__vma_start_exclude_readers+0x5b: lock cmpxchg %ecx,(%rdi)     vm_refcnt += VM_REFCNT_EXCLUDE_READERS_FLAG
                     +0x7a: mov %gs:current_task,%rbx
                     +0x8d: mov %rbx,0x1c8(%rax)              mm->vma_writer_wait.task = current
                     +0xaa: xchg %eax,0x18(%rbx)              set_current_state(state)
                     +0xad: mov 0x80(%r12),%eax; cmp %r13d,%eax   readers gone?
                     +0x9f: call schedule                     no: sleep   <- every handback
```

The source (`mm/mmap_lock.c`, Linux 7.0):

```c
static int __vma_start_exclude_readers(struct vma_exclude_readers_state *ves)
{
	...
	if (!refcount_add_not_zero(VM_REFCNT_EXCLUDE_READERS_FLAG, &vma->vm_refcnt)) { ... }
	err = rcuwait_wait_event(&vma->vm_mm->vma_writer_wait,
		   refcount_read(&vma->vm_refcnt) == tgt_refcnt, ves->state);
```

Since Linux 6.4 a page fault first tries to lock only its VMA
(`lock_vma_under_rcu()`), without the mmap lock. A writer that changes a
VMA under the mmap lock must first exclude that VMA's readers
(`vma_start_write()` -> `__vma_start_write()` ->
`__vma_start_exclude_readers()`): it marks the VMA's reference count and
**sleeps until the page faults already inside the VMA have left**.

In wrmem every `mmap()` extends the heap next to the existing anonymous
VMA, so it merges into the VMA that all 64 threads are faulting in. (The
image's misses are the merge path: `commit_merge`, `vma_prepare`,
`vma_complete`, `vma_adjust_trans_huge`, `anon_vma_interval_tree_*`,
`is_mergeable_anon_vma`, maple tree updates.) There are nearly always
faults in flight on that VMA, so the writer's critical section contains a
sleep. A combiner runs the waiter's section in its own context and cannot
sleep for it, so the copy stops at `call schedule` and hands the section
back; the waiter continues natively from that instruction, with the lock
held, and sleeps there. This is not a missing allow list entry and not
unlearned code: the frontier is the section's own blocking wait on other
threads, and it is reached in nearly every section.

The same wait explains the readers. While the writer holds the mmap lock
and has write-locked the VMA, every new fault on that VMA fails
`lock_vma_under_rcu()` (the VMA is write-locked in this mmap-lock
sequence), falls back to `lock_mm_and_find_vma()`, and waits for the mmap
lock for read behind the writer, whose section in turn lasts until the
faults it waits for have left. That convoy is 11% of the thread time,
against 1.5% for the writers' own waits.

Every handback of the mmap site that the daemon logged is at this
instruction (the other 4 of the 2 422 belong to a zone lock site). The
image also carries per-CPU frontiers that the runs did not reach
(`perf_iterate_sb`, `psi_memstall_enter`, timer code).

## 5. Why kd on lost 20% at 64 workers in m1, and not in m2

In m1 the daemon was still learning the mmap site: every new path through
the merge code is a miss, a rebuild of the 53 k instruction image and a new
publication (19 images in m1), and the kernel switched the site off every
256 handbacks while it learned ("still learning", so the deny list waited).
At 64 workers wrmem has a worker on every CPU; the daemon's rebuilds take
CPU time from one of them, and Metis' phases wait for their slowest
worker. The first learning run, with no image yet and so nothing delegated
or handed back, already took 8.98 s against 6.02 s for the discover run
before it. At 16-48 workers (free CPUs) kd on was level with kd off
(1.00-1.03), with 520 handbacks per two runs at 48 workers.

In m2, with m1's learned state, the daemon used 10-20 ms of CPU per run,
the mmap site was denied after three switch-offs in a row (60 s), the
page allocator sites delegated, and kd on took 6.01 s against kd off's
5.98 s. The handbacks themselves are cheap; m1's loss was the learning of
a large image that can never complete a section. (Not separated further:
m1's daemon was not pinned and its CPU time was not recorded.)

## 6. Is there room for a speed-up?

* Lock waiting is about 13% of the thread time natively at 64 workers
  (9.6% asleep, about 3.6% spinning), almost all of it the mmap lock.
  If all of it vanished the run would be at most 1/(1 - 0.13) = 1.15x
  faster.
* What delegation can take is the exclusive sections: the mmap writers
  (1.5% of the thread time waiting) and the zone lock (under 0.3%). The
  zone lock now delegates and gains nothing measurable; the writers cannot
  delegate (section 4). The readers' 11% is a convoy behind a writer that
  waits for readers; no lock implementation removes it, because the writer
  must exclude the faults of the VMA it changes.
* What would help is outside the lock: letting `mmap()` of a new range
  proceed while faults run in other ranges of the address space (the
  range-based approach of IntervalVM), or an allocator that grows its heap
  in larger steps (fewer merges into the hot VMA).
* Before Linux 6.4 every page fault took the mmap lock for read, which is
  where lock-level work on Metis had room; with per-VMA locks most of that
  contention is gone, and what remains is this writer/fault conflict.

**For the paper**: Metis wrmem is a case where delegation does not apply.
Its remaining kernel lock time is the mmap lock, and the exclusive section
(`mmap()` merging into the heap VMA) contains a blocking wait for the page
faults in that VMA (`vma_start_write()`), which only the waiting task can
perform; kdlock hands each such section back at the `schedule()` call, and
the daemon's deny list takes the site out after it has handed back
repeatedly, so the cost is bounded. kdlock is level with native (0.98-1.02
of native without delegation, and the same with it once the deny list has
acted).

## 7. Correction of the earlier explanation

`vm_mmap_pgoff` has been in `bench/allow/mm.txt` since the mm round, so in
the earlier Metis runs (`../apps-20261124-60cpu`: 270-519 handbacks per run
at 48-60 workers, 0-4 sections delegated) the mmap site was allowed and
handed back for the reason of section 4. What was not in the lists were
the page allocator's zone lock sites; allowed now, they delegate, without
an effect on the run time.

Checks: per-CPU lock bytes 0 of 64 after every step of m1 and m2,
`done_in_region` 0, `hb_region` 0 in m1 and m2, no kernel complaint.

## 8. mmap1 against Metis: the same mmap() lock site, different address spaces (mmc1, mmc1n)

The user's follow-up: why does will-it-scale mmap1 gain and Metis' mmap
not, and how do the two mmap() calls differ? Both take the mmap lock for
write at the same call site, `vm_mmap_pgoff+0xe7`. `mm_contrast_native.sh`
(kdnat26, fresh boot) runs mmap1 (64 threads, 6 s) and wrmem (64 workers)
once untraced and once under `contrast.bt`; `mm_contrast_kd.sh` (kdall44,
fresh boot) runs both with kd off and with one daemon (every lock user
allowed, mmap1 learned for six 10 s runs and measured, then Metis).
`data/mmc1n`, `data/mmc1`.

What the programs do: mmap1 maps 128 MiB of anonymous memory and unmaps it
again, never touching it (`bench/wis/tests/mmap1.c`). wrmem's allocator
grows its heap with small mmap() calls next to the heap, and the threads
write that memory at once.

Native, one traced run each (the counts per run; the traced mmap1 run made
87 k operations/s against 125 k untraced, so its rate is not used):

| | mmap1 | Metis wrmem |
|---|---|---|
| mmap / munmap | 1 048 k / 1 048 k | 32.5 k / 60 |
| VMA merges (`commit_merge`) | 1 048 k | 32.4 k |
| page faults (`handle_mm_fault`) | 4 k (untraced run: 6 k) | 3 755 k (untraced: 3 687 k) |
| faults that fell back to the mmap lock (`lock_mm_and_find_vma`) | 8 | 373 k |
| writer excludes a VMA's readers (`__vma_start_exclude_readers`) | 3 146 k calls, **0 slept**, 99.6% under 1 us | 32.7 k calls, **24.4 k slept (75%)**, mostly 4-16 us |
| mmap lock slow paths | writers 2 096 k, readers 63 | readers 372 k (48.0 s, 129 us each), writers 28.7 k (5.6 s) |

* In mmap1 nobody faults, so no VMA has page-fault readers: excluding
  them is an atomic add and a compare, and the writer never sleeps. The
  waiting is writers behind writers, about 2 M times per run, for sections
  that are short CPU work on the address space (maple tree, VMA
  allocation and accounting; about 1 us per section in kd's copy,
  `../numa-mm-20261124-64cpu`). That is the case combining is for.
* In Metis every mmap() merges into the heap VMA the threads are faulting
  in; three quarters of the writers find faults in it and sleep inside the
  section until they leave (section 4), and the waiting is mostly the
  faults that fell back to the mmap lock (readers).

kd (kdall44, the same boot for both; per run):

| | kd off | kd on | sections delegated | handed back | handback kind |
|---|---|---|---|---|---|
| mmap1, ops/s | 251.7 k | 251.4 k, 246.0 k | 15, 0 | 1 586, 1 340 | all `hb_miss` (code not yet in the image) |
| Metis, s | 7.20 (first run after boot) | 7.21, 7.17 | 0, 0 | 257, 257 | 210-214 `hb_frontier` (the `schedule()` of section 4), 43-47 `hb_miss` |

* mmap1's gain on this kernel is kd's plain rwsem path: kd off 251.7 k
  against native 125.2 k operations/s (2.0x; another kernel and boot),
  with the eras gating the other node (`era_gate` 383 k per run). Metis
  gets nothing from that path (kd off level with native, section 1),
  because its waiting is not a writer-to-writer handover.
* In this run mmap1 did not delegate: in 60 s of learning its two images
  (`vm_mmap_pgoff`, 52.8-54.6 k instructions; `__vm_munmap`, 46-55 k)
  were still missing paths (2 816 misses: anon_vma interval tree,
  `unmap_page_range`, maple tree), and the daemon denied each of them for
  60 s after three switch-offs counted "in a row" (`vm_mmap_pgoff` during
  the first learning run). Its handbacks are learnable misses, not
  frontiers; with a converged image (kdall41, `../numa-mm-20261124-64cpu`
  `data/ea1-summary.txt`) mmap1 delegated 3.07 M sections with 83 handed
  back at 32 threads, and delegation added 1.10-1.23x over kd off at 48-60
  threads. Metis' handbacks are the frontier, which no learning removes.
* Open: the deny list counted mmap1's switch-offs as "in a row" while the
  images were still learning; large mm images need longer than 60 s of
  load, and the rule denied them before they converged.

## 9. The daemon denied mmap1's sites while they were still learning: fixed, and mmap1 measured again (fx1)

Section 8's kd run of mmap1 delegated nothing: the daemon denied
`vm_mmap_pgoff` during the first learning run, and later `__vm_munmap`,
as images that had "everything learned" and were switched off three times
in a row. Looking at it (`miss_check.py`, `data/miss_check.txt`; a
diagnostic run on kdall44 whose daemon started from section 8's state):

* The images are right. Rebuilt offline from the learned state, the miss
  that repeated before the denial (`unmapped_area_topdown+0x0`) is in the
  image and the call from `vm_unmapped_area+0x16` reaches it; a daemon
  that starts with that knowledge never reports it.
* The accounting was wrong. The daemon reads the kernel's report ring
  between builds of seconds, so reports of the image a new one replaced
  arrive after the new one's publication. A switch-off whose reports were
  all for code already learned counted as "complete image, in a row".
* And learning is slow. The daemon built the sites of a batch in the
  order they became dirty, one 35-56 k instruction image after another;
  with every lock user allowed the mmap site's rebuild for its new misses
  waited about 25 s behind the page allocator's sites, switched off by the
  kernel every 256 handbacks meanwhile.

The change (`jit/kd_daemon.py`, commit `ac959c33`; TRANSLATOR.md): a
switch-off counts toward denial only if no miss was reported since the
image was published, and the daemon builds one site per pass, the one with
the most misses since its publication first.

**In one boot** (`mmap1_fix.sh` fx1, kdall44 fresh, every lock user
allowed): kd off (two rounds), then the previous daemon and the changed
one, each from a new state: 12 learning runs of 10 s at 64 threads and two
rounds at 16-64 threads, the first daemon's images dropped before the
second started (`data/fx1`).

| | previous daemon | changed daemon |
|---|---|---|
| switch-offs counted "in a row" | 44 | 1 |
| sites denied | 2 (`vm_mmap_pgoff`, `__vm_munmap`, 60 s each) | 0 |
| image builds | 51 (mmap site 26, munmap site 20) | 51 (27, 18) |
| distinct missing paths reported | 79 | 90 |

Learning itself stays slow with either: the two sections reach 80-90
rarely taken paths (maple tree, anon_vma interval tree, `unmap_page_range`,
`unlink_anon_vmas`, `unlink_file_vma_batch_*`), each a rebuild of a 56-59 k
instruction image, and in the 12 learning runs (2 min) neither daemon got
the sites to complete their sections. Both did during the measurement,
after about 3-4 min of contended load.

mmap1, operations per second (one run per point; native from kdnat26's u3
curve, another kernel and boot):

| threads | native | kd off | kd on, changed daemon, converged (round 2) | sections delegated | handed back |
|---|---|---|---|---|---|
| 16 | 277 k | 309 k, 297 k | 336 k | 4.36 M | 2 216 |
| 32 | 248 k | 284 k, 329 k | 308 k | 7.43 M | 794 |
| 48 | - | 261 k, 265 k | 298 k | 7.15 M | 710 |
| 64 | 125 k | 263 k, 328 k | 359 k | 8.60 M | 1 206 |

Once learned, mmap1's sections complete in the copy (0.01-0.05% handed
back; at 32-64 threads 8-18 k sessions of 430-910 sections per run). kd on
is 1.00-1.21x kd off (the mean of its two runs) and 2.9x native at 64
threads; kd off alone is 2.1-2.6x native there. kd off scatters by up to
25% between two runs of a point (64 threads: 263 k and 328 k), so the gain
of delegation over kd off is within about that. The previous daemon, once
its denials had run out, delegated about as much in its second round (4.2-7.2 M
sections at 32-64 threads) at 0.96-1.02x kd off; one run each, not
separable from the scatter.

Checks: per-CPU lock bytes 0 of 64 after each daemon, no kernel complaint.

What this means for the measurements of the micro benchmarks: a case
whose lock sections are this large needs minutes of learning; the curves
of `../micro-select-20261201-64cpu` start the daemon from the knowledge
learned in this boot's kernel before (the daemon's learning is cumulative
by design) and then learn each case for two 30 s passes.
