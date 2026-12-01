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
