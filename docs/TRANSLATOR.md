# Translator and daemon

The translator is a userspace component (`jit/`). It turns the kernel code
that follows a lock call into a relocated copy that a combiner can run on the
waiter's stack. This page states what it produces and the contract with the
kernel. Kernel side: [ARCHITECTURE.md](ARCHITECTURE.md) sections 5 and 9;
interfaces: [INTERFACES.md](INTERFACES.md).

## 1. Input and trust

Input is the live kernel text read through `/dev/kdlock` (`KD_IOC_READ`),
decoded with capstone, plus `/proc/kallsyms` for names and `KD_IOC_TEXT` for
text regions and their exception-table entries (core kernel and modules).
**Kernel and module source is trusted**; no semantic
safety proof is attempted. What is checked is structural: decodability, target
ranges, instruction support. Anything the translator cannot place correctly
becomes an exit, never a guess.

Requirements (stated, not verified): a kernel text base within sign-extended
imm32, and an image within rel32 range of kernel text. Run as root with
`kptr_restrict=0`.

Every build belongs to one **text generation** (read before symbols and text).
When modules come or go the kernel bumps it and refuses older images; the
daemon then rereads symbols and builds again (see INTERFACES 1).

## 2. What is copied and what is rewritten

The copy runs on the **origin's real stack** and the executor's CPU, so
almost every instruction is copied **byte for byte** (this also keeps `PAUSE`,
fences and `LOCK` prefixes exactly as they are). Only these change:

| Source | Copy |
| --- | --- |
| Direct `jmp`/`jcc`; short-only branches (`jcxz`, `loop*`) | go to the copied target (the short-only forms get their own emission kind because their 8-bit range cannot reach the copy) |
| Direct `call` | `push imm32` of the **source** return address, then jump to the copy of the target. The origin's stack therefore always holds ordinary kernel addresses and it can take over at any instruction |
| `ret` | compare chain over the known return targets (learned), then a learnable `MISS_RET` exit |
| Indirect `call`/`jmp` (including `__x86_indirect_*` thunks, unnamed module ITS thunks that are a single `jmp *%reg`, and `ret` through return thunks) | evaluate the target, compare chain over known targets, `MISS_IND` exit. This also removes return/indirect-branch mitigations from the copied path |
| rip-relative operands | displacement recomputed for the new address |
| `%gs:current_task`, `__stack_chk_guard`, `cpu_current_top_of_stack` | `%gs:kd_cpu.task / canary / stack_top` (via an absolute-modrm form) |
| Call to a release API | `cmp rdi, gs:[kd_cpu.root]`; equal → `UNLOCK` exit (section complete). If `gs:[kd_cpu.anc]` is nonzero a non-root release → `UNLOCK_ANC` exit |
| Call to a spin-class acquire | native call to its `_jit` alternative (same fast path; contended → `NESTED`) |
| Call to a sleeping acquire | `ACQUIRE` exit |
| Calls in the `native` list (memcpy, strlen, ..., `__rcu_read_lock`, `__rcu_read_unlock`) and the `kd_` functions the kernel lists as `KD_SYM_LOCAL` | native `call` |
| Any other `kd_` function | frontier |
| Calls in `skip` (`__fentry__`, `__might_sleep`, ...) | dropped |
| Inline `cond_resched()` static-call site, patched to `xor %eax,%eax` or a NOP | `mov rax, gs:[kd_cpu.task]; test byte [rax], TIF_NEED_RESCHED`; set → frontier exit at the site, clear → the site's own instruction |
| Frontiers | exit carrying the address of the first unexecuted instruction |

`__rcu_read_lock` and `__rcu_read_unlock` are called natively on purpose:
with preemptible RCU they count in the task structure, which only code
running as that task may change, so they must count for the executor; the
kernel carries the depth over to the origin (ARCHITECTURE 6).

A plain instruction whose operand cannot be relocated becomes a frontier at
that instruction; the rest of the site stays delegable. The displacement of
a rip-relative or `%gs`-absolute operand is located by the decoder and
checked against the operand's value; with an operand-size prefix (for
example `or %ax, %gs:x(%rip)`) the decoder reports a 2-byte displacement
although the encoding carries the usual disp32 behind ModRM, and the
translator finds it there. Before this, one such instruction anywhere in
the reachable code (it sits in `__raise_softirq_irqoff`) made the whole
site fail, which kept every section with an `rcu_read_unlock()` from being
delegated.

For kernels whose own locks are kdlock in part (the mmap lock), sections
run kernel code that takes native locks. Native spinlock acquires and
releases are called natively (no task identity; the preempt-count change is
moved to the origin as usual). Native sleeping-lock acquires
(`mutex_lock*`, `down_read*`, `down_write*`, ...), TLB shootdowns and
cross-CPU calls (`flush_tlb_mm_range`, `smp_call_function_many_cond`, ...),
`switch_mm*`, `__cond_resched` and `synchronize_rcu*` are frontiers: their
slow paths prepare to sleep for the task, act on "this CPU", or wait for
other CPUs, among them the origin's.

**Scheduling points patched out of the text.** With `preempt=full`
(PREEMPT_DYNAMIC), the kernel patches every inline `cond_resched()` call to
`cs cs cs xor %eax,%eax`, so no call to `__cond_resched` is left to
classify. Code such as `zap_pmd_range()` then relies on preemption instead:
`zap_pte_range()` stops when `need_resched()` is true, and the caller
retries the same address after `cond_resched()`. An executor runs the
session with preemption off, so a delegated `brk()` shrink spun there for
37 minutes with two mmap_lock writers queued behind it
(`bench/results/kdclaude/kdall-deleg-20261117-64cpu/`, section 3).

- **Finding the sites:** `KernelView.static_call_sites()` reads them from
  the kernel's static-call site tables, starting at the key `__SCK__name`.
  That covers the core kernel and every module, and leaves out init text.
- **Copying them:** each site of the calls in `frontier_static_call`
  (`cond_resched`) is copied behind a test of the origin's
  `TIF_NEED_RESCHED`, read through the redirected task (row above). The
  copy ends there exactly when native code would schedule, and goes on
  otherwise. A site patched to a real call stays a frontier.
- **Not included:** `might_resched` (from `might_sleep()` and
  `might_alloc()`). Nothing waits there for `need_resched` to clear, and as
  a frontier it ended every delegated `mmap()` and `munmap()` at its first
  slab allocation.
- **How it was established:** an unconditional frontier at the
  `cond_resched()` sites handed back about half of all brk1 sections.
  brk1 at 64 threads fell to 0.54 of no delegation, and with the check
  it is at 1.10.

The mmap paths need images of about 50 000 instructions after learning,
and the per-CPU regions (section 3a) add their code to that; `max_insns`
is 250 000 by default.

Handbacks for reasons the translator cannot learn are reported as
`KD_EV_HANDBACK` events (256 per image) and counted by reason in debugfs
(`hb_frontier`, `hb_miss`, `hb_acquire`, `hb_downgrade`, `hb_other`); the
daemon logs them with `-v`. A handback at a downgrade (`kd_vdown=0`) counts
as useful for the site's usefulness account: the write part ran on the
combiner. A handback of the read part after a downgrade the combiner kept
(`kd_vdown=1`, the default; counter `vdown_hb`) counts as a handback since
2026-11-20: a `munmap` of mapped pages always ends that way, at the TLB
flush, and delegating it loses 7 to 12% against not delegating it
(LevelDB with a thrashing table cache, 2.4 M sections in 20 s of which
0.2% completed; `kd_exec_one()` has the numbers and
`bench/results/kdclaude/plain-20261119-64cpu/` the runs).

A site that the kernel switched off (most executions handed back) is
switched on again by the kernel after a wait, 1 s at first and doubled
with each switch-off in a row up to 4 s (`kd_site_retry()`, counter
`site_retry`; up to 64 s until 2026-11-20). A trial starts with a full
report budget, and so does every site when a daemon enables delegation:
the reports of an image are bounded (64 misses), the event ring is lossy,
and a daemon that rebuilds its known sites at start did not read it
meanwhile, so an image could spend its budget unheard and then miss at
every section for good. The daemon now also reads the ring between
builds. What a site executes changes
with the workload: `mmap` and `munmap` were switched off by a test that
unmaps touched memory and stayed off for mmap1 until build #71; with the
short wait the `munmap` site follows the workload, off for one that unmaps
mapped pages and on within seconds for one whose sections complete.

The daemon denies a site itself (no image for `--deny-time`, 60 s,
doubled with each denial) when the kernel switched off an image that has
everything learned `--deny-after` times in a row (3): such an image will
not get better by learning. "Everything learned" means the image was
built from all the site's knowledge, the site is not waiting for a build,
and no miss has been reported since the image was published (since
2026-12-01: reports of the image it replaced arrive after the
publication, because the ring is read between builds of seconds, and made
an image that was still learning look complete; will-it-scale mmap1's
`vm_mmap_pgoff` site was denied in its first 10 s of learning). The
daemon builds one site at a time, the site with the most misses since its
image was published first (since 2026-12-01; before, the sites of a batch
in the order they became dirty, and with every lock user allowed the mmap
sites waited about 25 s behind the page allocator's while the kernel
switched them off). Both: `bench/results/kdclaude/metis-20261201-64cpu/`
README section 9.

The daemon's stored knowledge is keyed by release and build (`uname -r`
and `uname -v`). It is addresses; a rebuild under the same release moves
the text, and until build #70 the knowledge of earlier builds was
republished as images for addresses that were no longer lock calls.

**Frontiers** are: instructions with an exception-table entry (they rely on
their own address being in the table), except zero-padded loads (below), text
outside a live text region,
privileged/CPU-state instructions
(`stac`, `swapgs`, `wrmsr`, `iret*`, `sys*`, `hlt`, `int*`, `ud*`, `invlpg`,
`invpcid`, descriptor-table loads, `mwait`, VM instructions, `xsave*`,
`xrstor*`, `fxsave/fxrstor`), scheduler entry points, user-copy helpers and
get/put-user helpers, and text it cannot decode or that lies outside kernel
text.

Every exit records, through `mov` only (no flags, no registers clobbered
beyond what the exit stub saves), `exit_ip` (first source instruction not
executed), `resume` (generated-code address to continue at, when relevant),
`exit_code` and `aux`, and jumps to `kd_jit_exit`.

Layout: hot code first, exit stubs and miss paths in a cold area; the image
is linked at the address the kernel allocated (`KD_IOC_IMAGE_ALLOC` returns
the base), so rel32 displacements are final.

## 3. Discovery

Starting from the return address of the lock call, the translator follows
direct jumps and up to `call_depth` (5) direct-call edges. Deeper callees
start as `MISS_CODE` exits. At most `max_insns` (250000) instructions go into
one image. Known return addresses (callers inside the image) feed the `ret`
chains. Indirect branches start with an empty chain.

The site's own code is decoded first. Learned code roots and return
targets come after it, each again up to `call_depth` deep, in whatever
budget is left. A root that no longer fits stays a `MISS_CODE` exit. When
learned roots came first, the mmap and brk sites used up the budget before
their own code was reached, after about 20-60 learned roots. The build then
failed ("cannot decode site"), the daemon gave the site up, and the kernel
kept running the image it had.

## 3a. Per-CPU regions

The copy runs on the executor's CPU, so its per-CPU accesses are the
executor's (only task identity is redirected, section 2). That is right as
long as a stretch of code that depends on staying on one CPU also ends on
that CPU. Code that derives the CPU's identity (`this_cpu_ptr()` reads
`this_cpu_off`, `smp_processor_id()` reads `cpu_number`) relies on it until
it enables preemption or interrupts again: it keeps the pointer in
registers, and a local lock (`local_trylock_t`) marks its acquisition in that
CPU's memory and is released through a pointer derived again. An exit in
between moves the rest to another CPU, the origin's after a handback or
another combiner's after a published nested acquisition. Before this
analysis, brk1 handbacks at misses inside memcg's `obj_stock` region left
its `acquired` byte set on 57 of 64 CPUs for the rest of the boot
(`bench/results/kdclaude/appgrid-20261118-64cpu/`, section 6).

`Translator._pcpu_spans()` runs after discovery:

* **Region edges.** An identity read starts a region. Increments of
  `%gs:__preempt_count` and `cli` open a level, decrements, `sti` and `popf`
  close one; so do the `_irq`/`_irqsave`/`_bh` lock calls and their
  releases (`_lock_level()`), and a branch around `sti`
  (`local_irq_restore()`) closes it on both paths.
* **Walk.** Interprocedural through callee summaries per (entry, level,
  depth). A callee returns at the level it was called at. Whether a callee
  released the region is often decided by a result the walk does not
  follow (a failed `local_trylock()`), and summing both branches would leave
  regions open on paths that cannot run. In the read's own function a close
  ends the path, and its return continues in its callers within the image.
  At the site's own function the lock class decides: a sleepable-class
  section runs preemptibly (no region is open there), a spin-class section
  is itself one. Inside a callee a close does not end the walk (the slab
  sheaf helpers drop and take their lock again and return with it), but
  exits and calls are not followed while closed.
* **Not exits:** native helpers; spin-class releases (whether one releases
  the root is only known at run time; `kd_exec_one()` counts a completion
  of the outermost section with the section's preempt count changed, summed
  over all its executors, or IRQ-off still raised as `done_in_region`; the
  daemon's log names the place and the difference); `preempt_schedule*()` calls, which in the copy are never
  reached because the executor's `KD_EXEC_PIN` keeps the count above zero;
  noreturn calls (`__stack_chk_fail`, `ud2`); reporting paths (printk, the
  UBSAN handlers, the WARN `ud1` trap, `bad_page`, kfence and slab
  out-of-memory reports, `_REPORT`): a handback inside a report can still
  move a region, only after a report. Indirect calls are walked through their
  learned targets (`pcpu_ind_exits`).
* **Nested lock calls** inside a region call the native lock function
  instead of its `*_jit` entry, so a contended one waits on the executor
  (`kd_cpu.busy` stops it from publishing) instead of continuing on another
  combiner.
* **Policy (since 2026-12-02).** Any exit the walk finds in a region, at
  any depth, makes the region's identity read a frontier
  (`pcpu_near_depth: null`): the origin derives its own identity there and
  runs the whole region on its CPU. A call below `pcpu_walk_depth` (4)
  counts as an exit, and so does an indirect call's unknown target
  (`pcpu_ind_exits: true`). Region code is decoded `pcpu_walk_depth` calls
  deep whatever `call_depth` says. The analysis is repeated until no region
  changes and no new read turns up. With `-v` the daemon prints each
  per-CPU frontier and its reason.
* **Why every exit.** Until 2026-12-01 only an exit in the read's own
  function made the read a frontier (`pcpu_near_depth` 0); deeper exits
  stayed in the copy with `KD_X_REGION` and were counted as `hb_region`
  when taken with the region open. With the mm sites learned, about 10 000
  sections per pass were handed back inside `kvfree_call_rcu()` at
  `__mod_timer()` (the denied `timer_bases`), holding the executor's
  `krcp->lock` and a timer base lock with interrupts off, and one pass ended
  in a guest whose timer base and kfree_rcu locks on two CPUs were held by
  no running task, every other CPU waiting for those two to answer TLB
  flush IPIs (`bench/results/kdclaude/micro-select-20261201-64cpu/` README
  section 5; the exact chain is not established). The price, measured when
  this policy was first tried: without value analysis the walk cannot tell
  that a slab or memcg slow path runs only after the lock was dropped, so
  the slab and `obj_stock` regions become frontiers at every vma
  allocation; in the per-CPU check of 2026-11-19 (64 threads, 10 s each)
  mmap1 and mmap2 delegated 0 sections and brk1 451 362, against 11.29 M,
  11.22 M and 14.09 M with the depth-0 policy
  (`bench/results/kdclaude/appgrid-20261118-64cpu/`, section 8).
* **Limits:** reporting paths are stepped over (above); `kd_exec_one()`
  still counts `hb_region` (an upper bound: an inner lock held at an exit
  counts too), and runs report it with the per-CPU lock bytes
  (`pcpu_check.sh`).

### Which per-CPU data a section can touch

Only three `%gs` accesses are redirected to the origin (section 2); the
region analysis follows CPU identity and the preempt count; every other
per-CPU access is the executor's. To see what "every other" is for the
sites in use, `kd_daemon.py --gs-report FILE` appends one JSON line per
image built (`Translator.gs_report()`): each per-CPU symbol the image
accesses, its class (`origin`, `cpu`, `executor`, or `pointer` for `%gs`
with a register), the reading and writing instructions and their
functions. `jit/gs_summary.py FILE [--site NAME] [--all]` tabulates it. An
`executor` symbol whose value belongs to the task and not to the CPU would
be a defect of the redirection; the sites of the fork and exit paths
(`copy_process`, `release_task`, the anon_vma and `i_mmap` sites) were
read through on 2026-11-20 and have none (counters, softirq and preempt
state, NUMA node, slab and page allocator caches, `int_active_memcg`).
The list is static: it includes code the section never reaches.

**Zero-padded loads in the copy** (since 2026-11-24). An instruction with an
exception-table entry is found by its own address, so a relocated copy has
no entry unless the image carries one. An image carries one for
`load_unaligned_zeropad()` (`EX_TYPE_ZEROPAD`): word-at-a-time name hashing
and comparison (`d_same_name`, `__d_lookup_rcu`, `full_name_hash`,
`hashlen_string`, `link_path_walk`, `__siphash_unaligned` in Linux 7.0).
Its handler reads the aligned word of kernel memory below the fault, shifts
it into the destination register and continues at the next instruction; it
uses nothing of the CPU or the task. The copy is the `mov` byte for byte
with the fixup label right after it, which the kernel checks at load
(`KD_IOC_IMAGE_LOAD`), writes the entry into the image's tail past its code
and adds the image to the list `kd_search_extables()` walks, hooked into
`search_exception_tables()` after the kernel's, modules' and BPF's tables
(KERNEL_INTEGRATION.md). The list holds only images with entries, and a
freed image leaves it one grace period before its memory goes. Taken fixups
are counted in `img_fixup`. No code is added to the copy. Translator setting
`zeropad_loads` (default true; false hands them back as before). Effect
(`bench/results/kdclaude/extable-20261124-64cpu/`): FxMark MWRM's rename
sections, handed back at `d_same_name` before, delegate whole; in one boot
that is 0.95-0.97 of handing back on one node (8-32 workers) and 1.03-1.07
across both nodes (48, 64).
The kernel allows no other type (`KD_IOC_FIXUP`). In Linux 7.0 the other
types sit mostly on instructions that work on the CPU or the task:
`EX_TYPE_DEFAULT` on shadow-stack writes, `rdmsr`/`wrmsr`, a segment load,
`fwait` and `copy_mc`; `EX_TYPE_FAULT` on TDX calls; `EX_TYPE_IMM_REG` on
futex user-word atomics, segment moves and `xsave`; `EX_TYPE_UACCESS` on
user accesses and `copy_from_kernel_nofault()`. They stay frontiers.

**User accesses in the copy** (since 2026-11-24, kdall40, at the user's
request; translator setting `user_access`). A user access runs with AC set
after a `stac`, so the copy reaches one only after its own `stac`, and
every `stac` is guarded (`_user_guard()`). The access is the origin's only
if three things hold, and otherwise the origin continues at the `stac`
(`KD_X_OP_USER`, counted in `hb_user`):

1. this CPU runs the origin's address space: the executor is a thread of
   the origin's process (`current->mm` equal; a task in a system call has
   its own mm loaded and is not lazy);
2. with the origin's protection keys: PKRU is per thread, and the origin
   records its own when it queues (`kd_regs.pkru`);
3. natively, too, a fault there would not be handled, so that the copy's
   fixup gives the native result (the executor runs pinned and never
   handles a user fault): the section holds a spin-class lock
   (`in_atomic()` natively), or the origin has page faults disabled
   (`task_struct.pagefault_disabled`, which the copy's own
   `pagefault_disable()` raised through the substituted `current`).

The kernel computes 1 and 2 once per section into bit 2 of
`kd_cpu.pinned`, and 3's lock class into bit 3 (`kd_user_bits()`; only for
sites whose image guards, `KD_LOAD_USER`, otherwise bit 2 is set and the
guards hand back). The guard tests the two bits and, for a sleepable lock,
reads `pagefault_disabled` of `kd_cpu.task` (offset in `kd_info`). The
accesses themselves (`EX_TYPE_UACCESS`, `EX_TYPE_UCOPY_LEN`,
`EX_TYPE_IMM_REG`: loads, stores, `rep movs` copies, futex word atomics)
are copied byte for byte with entries in the image's exception table; a
fixup that is not the next instruction is an edge of the copy to the copy
of its target (or an exit to the origin there), and the per-CPU region walk
follows it. An exit inside a `stac ... clac` window gives the origin its AC
back with the flags; `kd_jit_exit` clears AC on the executor. With these
types allowed, `copy_from_kernel_nofault()` (a `UACCESS` entry on a kernel
address, no `stac`) also runs in the copy. Allowed only with SMAP, which
makes a user access without the guarded `stac` impossible. Instructions
with segment-register operands are frontiers (some carry `EX_TYPE_IMM_REG`
entries; a selector is the executor's task's). Out-of-line helpers
(`__get_user_*`, `copy_user_*`, `_copy_from_user`) stay frontiers.

**User accesses whose fault the native kernel handles** (since 2026-12-02,
ABI 9, translator setting `user_restart`; sleepable-class images only,
spin-class images are as above). Condition 3 kept every section that copies
user memory under a mutex or rwsem out of the copy: the pipe mutex,
`f_pos_lock` around `read()`, `write()` at `fault_in_readable()`
(`bench/results/kdclaude/pipe-deleg-20261202-64cpu/`). Now the guard of
such an image tests conditions 1 and 2 only, and what a fault means is
decided when one happens:

* Every user-access instruction of the image has, beside its entry, a
  **restart stub**: an exit that hands the section back at that
  instruction (`KD_X_OP_USER`; `kd_ex_entry.restart_off`). The kernel keeps
  the stubs in a second table, entry for entry, as plain jumps
  (`EX_TYPE_DEFAULT`: no register is touched).
* On a fault in the copy, `kd_search_extables()` returns the restart entry
  when the native kernel would handle the fault for the origin
  (`kd_user_fault_restarts()`): a sleepable-class root, the origin's
  `pagefault_disabled` zero, and the executor's preempt count as the
  section started (`kd_cpu.exec_pc0`: the section has taken no spinlock
  and not disabled preemption). The fault returns to the stub with the
  registers and flags of the fault; the origin runs the instruction again
  on its own CPU and takes the fault itself. Otherwise the fixup is what
  the native kernel does too, and the copy takes it. Counter
  `user_restart`.

**Why this is the origin's access** (the argument; each point was checked
against the 7.0 source the kernels are built from):

1. *What a user access depends on.* In kernel mode a load or store to a
   user address depends on the address space (page tables), the thread's
   protection keys (PKRU), AC, and the page-table view of the CPU it runs
   on. The executor is a thread with the origin's `mm` loaded and the
   origin's PKRU (bit 2, computed per run), and it is a CPU of that mm's
   `mm_cpumask`, flushed like any other. The origin itself could have been
   running on that CPU. So an access that succeeds in the copy is an access
   the origin could have made natively, with the same effect on memory, and
   accessed/dirty bits are set in the same page tables.
2. *AC is set only behind the guard.* A user access needs AC (SMAP is
   required, `kd_ex_allowed()`). In the copy AC is set by a guarded `stac`,
   by a `popfq` whose flags image has AC (`smap_restore()`; guarded the
   same way since 2026-12-02, `_thread_guard()`), or by an executor
   installing a packet's flags, and `kd_ctx_compatible()` refuses to run
   another task's packet with AC set (the kernel calls no lock function
   with AC set; objtool enforces that). Within one run the executor's mm
   and PKRU do not change (`wrpkru` is a frontier), and the origin's do not
   while it waits.
3. *A fault that would be handled natively is taken by the origin.* The
   executor never handles a user fault: it runs pinned, so
   `do_user_addr_fault()` returns at `faulthandler_disabled()` before it
   enables interrupts, counts the fault or looks at the mm, and goes to
   `fixup_exception()` (`kernelmode_fixup_or_oops()`). With the restart
   entry the only effect is `regs->ip`. x86 faults are restartable: the
   registers of the fault are the state before the instruction, or for
   `rep movs` the progress so far, exactly what a native fault leaves for
   the return from the handler. The origin continues from that state
   (source return addresses on its own stack, section 2), so the fault's
   handling, with its accounting, memory cgroup charge, userfaultfd wait,
   NUMA hinting or SIGBUS-turned-`-EFAULT`, happens in the origin as it
   would have. What remains on the executor is the fault's tracepoint.
4. *A fault that would not be handled natively takes the fixup in the
   copy.* The decision must never report an access as failed that the
   native kernel would have completed. It takes the fixup only when the
   root is spin-class, or the section raised the preempt count, or the
   origin has page faults disabled: in each case `faulthandler_disabled()`
   is true natively as well (`in_atomic()` or `pagefault_disabled()`;
   `CONFIG_PREEMPT_COUNT` is on with `PREEMPT_DYNAMIC`). In every other
   case it restarts, which is right even when the native kernel would not
   handle the fault either (interrupts off, a `#GP` on a non-canonical
   address, a kernel address under `copy_from_kernel_nofault()`): the
   origin then gets the native fixup natively.
5. *Nothing else reaches the fault path differently.* KVM injects an
   asynchronous "page not present" fault only in user mode
   (`__kvm_handle_async_pf()` panics otherwise). A machine check in the
   copy sees the preempt count of NMI context, so it gets the real entry
   and its type. A handback at the stub is an exit inside the access
   window like any other (AC goes to the origin with its flags).
6. *Per-CPU regions.* A user access with a restart stub is an exit for
   the region walk (section 3a): a region that contains one starts with a
   frontier, so no restart hands back with a region open.

The thread's protection keys are also read by code that is not a user
access: `pte_access_permitted()` in GUP reads PKRU. `rdpkru` is therefore
guarded by bit 2 like a `stac` (an image with such a guard is loaded with
`KD_LOAD_USER`), and `wrpkru` is a frontier (both since 2026-12-02; before,
a copy read and wrote the executor's keys).

Limits: the site accounting counts a restart as a handback, so a workload
whose copies mostly fault switches its site off (15%); the measurements
and the forced-fault test are in
`bench/results/kdclaude/pipe-deleg-20261202-64cpu/`.

**TLB shootdown in the copy** (`native_flush`, since 2026-11-23,
`kdall37`). `flush_tlb_mm_range()` is called natively on the executor
instead of being a frontier: it flushes for the mm it is given from any
CPU (this CPU's TLB if it has the mm loaded, IPIs to the other CPUs of
`mm_cpumask`, the origin's among them). An origin that waits with
interrupts off (`kd_regs.wait_irqoff`, bit 1 of `kd_cpu.pinned`) could not
answer; a guard in front of the call hands the section back then. Other
cross-CPU calls (`flush_tlb_kernel_range`, `smp_call_function*`) stay
frontiers.

**Origins pinned before the lock call** (since 2026-11-23, `kdall36`).
A spin-class waiter whose preempt count at publication is more than its
lock entry added, or whose caller had interrupts or softirqs off, was
pinned to its CPU before the call (`kd_pinned_before()` in
`kernel/kd_core.c`; the entry is found from the call before the return
address, anything else counts as pinned). Code it ran before the call may
hold values of its CPU, so the copy must not use the executor's per-CPU
data: `kd_regs.pinned` goes to `kd_cpu.pinned` for each run of the copy,
and the translator puts a guard in front of every per-CPU access of the
executor's data (`_pinned_guard()`: `testb $1, %gs:kd_cpu.pinned; jnz` to
a frontier exit with `KD_X_OP_PINNED`, inside `pushfq`/`popfq` when the
flags are live; counted as `hb_pinned`). Not guarded: the redirected
identity (current task, canary, stack top) and the preempt count.
`pinned_guard` "all" (default), "identity" (only reads of `this_cpu_off`
and `cpu_number`) or "off". Sleepable-class sites get no guards: they are
never called pinned, and a continuation inside a per-CPU region does not
move to another executor (`_span_nested`). About 200-240 guards per
spin-class image, a third of them saving the flags. In one boot, guard
and no guard gave the same rates within the spread; the guard fired 1 500
to 5 000 times per pass in the nested page cache sites (`__remove_mapping`,
`__filemap_add_folio`) and `set_current_blocked`
(`bench/results/kdclaude/pcpu-waiter-20261123-64cpu/`).

**Denied per-CPU variables** (`pcpu_deny` in the translator's
configuration, since 2026-11-23; at first an allow list, turned into a deny
list the same day at the user's choice, so that more sections stay
delegable and a new site needs no list work). A per-CPU variable the copy
reaches by name, directly (`%gs:var`) or through `this_cpu_ptr()` (`mov
%gs:this_cpu_off, R` followed within a few instructions by `var(R)`, `lea
var(R)` or `add $var, R`; `_this_cpu_var()`), that matches the deny list
makes that instruction a frontier: the section goes back to its origin
before touching it (`_pcpu_refused()`; the daemon prints "per-CPU frontier
at F: per-CPU variable V not allowed"). Every other per-CPU variable is the
executor's, as before. The entries are data bound to its CPU, whose use for
another CPU's section is wrong: timer and hrtimer bases (a pinned timer
would land on the executor), run queues, tick, scheduler and TLB state,
FPU ownership, perf contexts, printk and watchdog state, exception stacks,
vmalloc preload. `pcpu_allow` ("*" by default) is applied in front of it.
Accesses whose variable is not known statically (`%gs` with a register:
percpu refcounts and counters, slab CPU caches; a `this_cpu_ptr()` the
look-ahead does not resolve) follow `pcpu_unknown` ("allow" by default).
On `kdall31` an allow list that refused the same variables and no list
gave the same rates (`bench/results/kdclaude/pcpu-waiter-20261123-64cpu/`);
with them refused, `mod_timer()` and `hrtimer_start_range_ns()` in
sections hand back with a raw spinlock held (counted as `hb_region`, about
7 000 per pass).

## 4. Learning loop (daemon)

```
kernel: contended site without image  -> KD_EV_REQUEST
kernel: image runs, meets unknown     -> MISS_CODE / MISS_IND / MISS_RET (budget 64/image)
kernel: most executions handed back   -> SITE_OFF
daemon: poll events (10 ms), add to cumulative knowledge, wait 50 ms (settle),
        rebuild the whole site, publish, save state
```

* Knowledge per site (`Learned`): extra code roots, indirect targets keyed by
  branch address, return targets keyed by `ret` address. It is cumulative and
  saved as JSON per kernel release (`/var/lib/kdlock/learned.json`); a restart
  republishes everything known.
* The current invocation never waits: a miss hands the section back to its
  origin, and the report only improves later images.
* Convergence is by rounds: each round exposes one more layer of targets.
  Raising `call_depth` (via `--config`) covers deeper static chains in the
  first image.
* A site the translator cannot handle (`TranslationError`, load error) is
  added to a failed set and left undelegated. `ESTALE` (text changed during
  the build) only schedules another build.
* `KD_EV_TEXT_GONE`: knowledge inside the range is discarded (sites, code
  roots, indirect and return targets) and every other site is republished,
  since the kernel dropped all images.
* An allow list (`--allow FILE`, fnmatch patterns over function names, one
  per line) limits which sites get images. A site in a function that matches
  no pattern is never built, and its waiters queue plainly. The refused sites
  are listed when the daemon exits. This is how delegation is switched on
  lock user by lock user in a kernel where every lock is a kdlock
  (`bench/allow/`).
* Images stay loaded when the daemon exits, and the kernel asks only for
  sites without an image. To start a measurement from new images, drop the
  old ones (`Device.site_drop()`, as `deleg_mm.sh` does).
* `KD_EV_REQUEST` always triggers a build; the kernel sends it only for sites
  without an image. With adaptive delegation that is a site whose lock has
  reached delegation mode: a lock that stays in plain mode never asks.
* Known weakness: the state file is keyed by address and kernel release. A
  module loaded at another address after a reboot leaves entries for
  addresses that now hold other code; the daemon builds images for them
  that no waiter ever looks up (or fails to, with a logged error). They are
  dropped only when their text range goes away while the daemon runs.

## 5. Contract the kernel assumes of an image

1. Entry: registers and flags as left by `kd_jit_enter` from the packet; the
   image starts at the instruction after the lock call.
2. It never leaves except through an exit stub or by `kd_jit_exit`.
3. Calls to native code obey the System V convention; flags are dead at
   `call`, `ret` and indirect branches (assumption 3 in ARCHITECTURE 11).
4. The origin's stack below `rsp` is used as a normal stack; interrupts on the
   executor CPU push onto it.
5. An exit's `exit_ip` is exactly the next instruction the origin must execute,
   with all earlier effects (including pushed return words) complete.

## 6. Files

| File | Role |
| --- | --- |
| `jit/kd_daemon.py` | event loop, knowledge, build/publish, state file |
| `jit/kdjit/translator.py` | decode, classify, emit, link |
| `jit/kdjit/kernel.py` | `/dev/kdlock` wrappers, kallsyms, text page cache, text regions and fixups, generation |
| `jit/kd_dryrun.py` | build images for the lock calls in named functions without loading; print summary or code |
| `jit/requirements.txt` | `capstone` |

Run: `python3 jit/kd_daemon.py [--config policy.json] [--state FILE] [--allow FILE] [-v]`.
Policy lists and values (`native`, `skip`, `frontier`, `frontier_prefix`,
`frontier_static_call`, `need_resched_offset`, `need_resched_mask`,
`call_depth`, `max_insns`, `pcpu_near_depth`, `pcpu_walk_depth`,
`pcpu_ind_exits`) are overridable from the JSON config.
