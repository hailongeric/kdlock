# Lock families and API

Per-family protocol, public API and semantics. The shared machinery (queue,
session, executor, handback) is in [ARCHITECTURE.md](ARCHITECTURE.md); this
page only states what differs per family. Prototypes are in
`include/kdlock/kd_api.h`, object layouts in `include/kdlock/kd_types.h`.

## 1. API overview

Every lock operation is an **out-of-line call**. That is a protocol
requirement: generated code recognises lock operations by call target, so an
inlined release would let a delegated section run past its end. With
`CONFIG_KDLOCK`, the `CONFIG_INLINE_*` variants and
`CONFIG_UNINLINE_SPIN_UNLOCK` must be configured so no unlock is inlined.

| Family | Delegable acquire (assembly stubs) | Local-only |
| --- | --- | --- |
| spinlock | `kd_spin_lock`, `_irq`, `_irqsave`, `_bh` | `kd_raw_spin_lock{,_irq,_irqsave,_bh}`, `kd_spin_trylock{,_bh,_irq,_irqsave}`, `kd_arch_spin_{lock,trylock,unlock}` |
| rwlock | `kd_write_lock`, `_irq`, `_irqsave`, `_bh` | `kd_read_lock{,_irq,_irqsave,_bh}`, `kd_read_trylock`, `kd_write_trylock{,_irqsave}`, `kd_arch_{read,write}_{lock,trylock,unlock}` |
| mutex | `kd_mutex_lock`, `_interruptible`, `_killable`, `_io` | `kd_mutex_trylock` |
| ww_mutex | none | `kd_ww_mutex_lock{,_interruptible}`, `kd_ww_mutex_lock_slow{,_interruptible}`, `kd_ww_mutex_trylock` |
| rwsem | `kd_down_write`, `_killable` | `kd_down_read{,_interruptible,_killable}`, `kd_down_read_trylock`, `kd_down_write_trylock`, `kd_downgrade_write` |

Releases are ordinary C functions (`kd_spin_unlock*`, `kd_write_unlock*`,
`kd_read_unlock*`, `kd_mutex_unlock`, `kd_ww_mutex_unlock`, `kd_up_write`,
`kd_up_read`). The translator knows them by symbol: a call to one with `rdi`
equal to the session root ends the section.

**Coverage.** These are all operations the Linux 7.0 headers declare for
`spinlock_t`, `raw_spinlock_t`, `rwlock_t`, `struct mutex`, `struct ww_mutex`
and `struct rw_semaphore`; `integration/kd_linux_map.h` maps each native name.
The lockdep-only variants (`_nested`, `_nest_lock`) are the plain operations
without lockdep, and the reader `_non_owner` forms are the plain reader
operations because no reader owner is recorded. Helpers: `kd_spin_is_locked`,
`kd_spin_is_contended`, `kd_rwlock_is_contended`, `kd_mutex_is_locked`,
`kd_mutex_get_owner`, `kd_ww_mutex_is_locked`, `kd_rwsem_is_locked`,
`kd_rwsem_is_write_locked`, `kd_rwsem_is_contended`. `bench/kd_bench.c`
(`KDB_IOC_APITEST`) calls every variant once and checks lock state, interrupt
flag and preempt count against what the native variant leaves.

**What "delegable" means for the sleeping and signal variants.** A caller
of `kd_mutex_lock_interruptible/_killable/_io` or `kd_down_write_killable`
whose section is delegated gets 0, like an uncontended caller. Signals are
looked at only once the caller parks, where the native rules apply
(`-EINTR`); `_io` accounts the parked wait as I/O wait. Readers, trylocks and
ww mutexes never publish a continuation: a reader runs concurrently with
other readers, a trylock does not wait, and a ww acquisition may have to
back off.

**How a ww acquisition waits.** First trylock. Then, if the context holds
no lock and no waiter is parked, it spins in the mutex's spinner queue while
the holder runs, as a plain mutex caller does (`kd_mutex_spin_lock()`).
Then it parks, with the wait-die check each time it looks at the lock. Once
parked and first, it spins for the holder as a parked mutex waiter does
(section 4), but a context that holds locks does not while the holder has a
context (`kd_mutex_ww_may_spin()`): the lock could pass to an older context
that then waits for one of its locks, and the two would spin on each other.
This is the native `ww_mutex_spin_on_owner()` policy for wait-die:
- a context that holds nothing never has to back off;
- a context that holds locks must be able to back off at every look;
- a spinner must not take the lock from an older parked context.

**All users of one object must use kdlock.** Queue encodings and layouts are
not interchangeable with the native locks; replacing a lock type means
replacing the object and every caller (see
[KERNEL_INTEGRATION.md](KERNEL_INTEGRATION.md)).

**What may be delegated.** Only a caller in task context, with an image for its
call site, whose lock is in delegation mode (ARCHITECTURE 7a), and whose saved
interrupt state the executor can honor (`kd_ctx_compatible`). Everything else
queues as a plain waiter. A delegated section must not sleep on the combiner;
every call that can sleep is a frontier exit and ends the delegation at that
call.

## 2. Spinlock

* The queue word **is** the lock, with the layout of the native queued
  spinlock. In plain mode it also behaves like it: a free lock with no
  waiter is taken by one cmpxchg of the whole word, the first contender
  becomes the *pending* waiter and spins on the lock byte, later ones join
  an MCS queue whose head waits for holder and pending waiter to leave and
  then takes the lock with a plain store. Nobody can barge past a queue.
* In delegation mode a contended caller of a delegable entry publishes its
  continuation and queues the same way; the queue head, once it holds the
  lock, serves the waiters behind it and then hands the head role on.
* **A spinlock enters delegation mode when its queue is deep**
  (`kd_deleg_enter` waiters, `kd_deleg_streak` samples in a row), on one
  node as across nodes (`kd_deleg_numa` default 0 since 2026-11-24, the
  user's decision; with 1 it also needs a waiter of another NUMA node,
  ARCHITECTURE 7a).
* **The slow path does not load the lock word on entry.** The entry stub
  passes the value its failed fast path got, as the native slow path gets
  it, and a caller that saw a queue there does not look at the word a
  second time before it queues. Every load of the lock's line by an
  arriving caller competes with the holder and the queue head, who pass the
  lock on through that line. will-it-scale lock1 (`files->file_lock`, ten
  million handovers a second; nothing is delegated) against the native
  kernel at 8 / 16 / 32 threads, kdall19, one boot, 4 rounds: 0.91 / 0.85 /
  0.92 with the load on entry, 0.97 / 0.93 / 0.97 with the value passed,
  0.97 / 0.95 / 0.97 without the second look as well.
* `kd_raw_spin_lock*` and the `kd_arch_spin_*` level use the same word but
  **never publish** (scheduler, timers, lock internals) and never combine.
* `_irq`, `_irqsave` and `_bh` entries are delegable: the section runs with
  the origin's logical IF/BH state (see ARCHITECTURE 6). Their releases apply
  the matching logical effects when they are the session root release
  (`kd_apply_unlock`).
* Release is a byte store. A holder that has a role-exchange offer to
  answer finds out from its own CPU's state (`kd_cpu.xcount`), not from the
  lock word.

## 3. Rwlock (writer-preference queued, qrwlock-like)

* `cnts`: writer byte (`0xff` = locked), writer-waiting bit (`0x100`), reader
  count from bit 9. `wait` orders slow-path readers and writers.
* **Writers are delegable.** A queued writer at the head takes `wait`, sets the
  waiting bit, waits for readers to drain (`kd_rw_post`) and takes the writer
  byte. As combiner it keeps **both** `wait` and the writer byte while serving
  the writers behind it; release only clears the writer byte, so after a
  handback the origin releases with the ordinary call while the combiner still
  holds `wait` and reacquires the byte as the next writer (`keeps_q`).
* **Readers are never delegated** and run on their own task. A session stops
  at the first queued reader, which preserves FIFO between readers and writers.
  Interrupt-context readers do not queue behind waiting writers (as in
  qrwlock), so an interrupted reader cannot deadlock.
* Cost note: delegation only helps writers. Reader-heavy mixes are
  determined by the reader path and the writer-wait bit.
* **The plain writer slow path is the native one** (`kd_rw_post()`): a
  queue head that finds nobody in takes the lock with one operation and
  announces its wait (`WWAIT`) only otherwise, and it takes the era
  measurements at one write acquisition in `kd_rw_era_sample` (16) per CPU.
  Until 2026-11-19 it announced first and measured every time, and in plain
  mode, where every contended writer is a queue head of its own, each
  measurement stored averages in a line all writers of the lock share. The
  rwlock was at 0.83-0.87 of the native rwlock with 20% writes from 6
  workers on (nano, kdnat11); with both changes 0.94-1.02 (kdnat12, in-boot:
  measuring every time 0.91-0.99, one in 16 as with no eras at all)
  (`bench/results/kdclaude/plain-20261119-64cpu/`).
* **Across NUMA nodes** a session's own order cannot help while readers are
  present, because each queued reader ends the session (round 10: 1.4-1.8
  sections per session with 20% writes). Under pressure the lock therefore
  serves one node at a time (an *era*, ARCHITECTURE 7b): a reader that met
  a writer, and a writer whose fast path failed, wait for their node's era
  before they queue, polling the era word and not the lock. The wait is
  bounded by twice `kd_rw_era_ns` and ends at `need_resched()`; a caller
  with interrupts or bottom halves off, or outside task context, does not
  wait at all. A reader that finds no writer is never held back.

## 4. Mutex

* `q.locked` is the lock; everybody acquires by cmpxchg on that byte, so
  parked waiters, the queue head and new callers compete like in the native
  mutex.
* Two kinds of waiter:
  * **Spinning** waiters stay in the MCS queue **while the owner is running**
    (`kd_mutex_can_spin`: no `need_resched()`, owner on a CPU), the role the
    optimistic-spin queue has in the native mutex. They are non-preemptible.
    In plain mode they wait on their own stack and each takes the lock
    itself at the queue head. In delegation mode they publish their
    continuation; the queue head, once it owns the mutex, runs their
    sections before its own.
  * **Parked** waiters sleep on `->waiters` under `wait_lock`.
* **Only the queue head judges the holder in plain mode.** A queued waiter
  that published its section looks at the owner every `KD_OWNER_POLL`
  (1024) iterations and withdraws when it is off its CPU. A plain waiter
  withdraws only at `need_resched()`; the queue head parks at once when the
  holder does not run and passes the head role on, so the queue drains one
  waiter at a time. Only the head of the native mutex's optimistic-spin
  queue watches the owner as well. When every queued waiter watched it, a
  holder off its CPU for a moment sent all of them into the wait lock and to
  sleep at once (kdall6, locktorture mutex_lock with one writer per CPU:
  12 700 withdrawals and 15 400 sleeps in 13 s). locktorture against the
  native twin, kdall6 -> kdall7 (other boots, so indicators): mutex_lock
  0.62 -> 0.71 with 64 writers and 0.69 -> 0.85 with 128, ww_mutex_lock
  0.64 -> 0.76 and 0.65 -> 0.88
  (`bench/results/kdclaude/kdall-native-20261117-64cpu/`, section 8).
* A spinning waiter becomes a parked one by **withdrawing first**, and a
  section is executed by exactly one of the waiter and the combiner
  (`kd_node_abandon()` in `kd_internal.h`):
  * The combiner announces a waiter with a plain store (`claim = true`)
    and reads its `state` after a full barrier. It announces the waiter
    after next while it executes the current one, so nothing waits for the
    store.
  * The waiter withdraws with `WAIT -> ABANDON` by cmpxchg and then reads
    `claim`. If it is clear, the waiter has left and the head unlinks the
    node (`ABANDON -> DROP -> FREE`). If it is set, the waiter takes the
    withdrawal back (`ABANDON -> WAIT`) unless the head already moved the
    node to `DROP`.
  * A head that does not execute an announced waiter clears `claim` while
    it still is the head.
  * Before build #57 the combiner claimed with a cmpxchg `WAIT -> RUN` per
    section. The waiter polls that line, so the locked instruction waited
    for an exclusive copy each time: 72% of `kd_session`'s samples for
    rwsem writers at 64 workers (#56). Without it, rwsem writers only went
    from 2.04 to 2.60 Mops/s at 64 workers and from 2.14 to 2.70 at 32
    (#57 against round 7; TCLock 2.58 and 2.70 in the same boot).
* **Handoff.** A parked waiter that keeps losing sets `KD_QF_HANDOFF`; a
  running session then stops early, and the next release takes the lock
  again for the first parked waiter (`owner` changes, the waiter is woken)
  unless somebody was faster in between, in which case the flag stays for
  the release after that. This bounds sleeper starvation in practice; it is
  not the strict handoff of the native mutex.
* **A handoff is granted only to a waiter that is running**
  (`kd_handoff_running`, default 1). If the requester went back to sleep,
  the release only wakes it and the request stays for the release that
  finds it running. A grant to a sleeping task left the mutex with an
  owner off the CPU until the wakeup arrived; the queue head and every new
  caller then parked as well and asked for a handoff in turn. Measured
  (#58, in-boot alternation, 3 rounds, mutex c01, Mops/s): 64 workers
  2.15-2.31 -> 2.62-2.67 with parked waits per second from 7900-13100 to
  390-770; 40 workers 2.44-2.64 -> 2.69-2.70; 32 workers 2.74-2.75 ->
  2.79-2.80; c16 at 64 workers 2.27-2.35 -> 2.50-2.52.
* Release is one atomic operation whether or not spinners are queued: a
  locked subtraction clears the lock byte and returns the flags as they
  were, so there is no lost wakeup. The lock word is not read before the
  release and nothing is read after it (either costs a cache transfer on
  the handover path); what a flag asks for (`SLEEPERS`, `HANDOFF`, `XHEAD`)
  is done after the release, with the lock taken again where needed.
* **A parked waiter is woken once** (`KD_QF_WOKEN`, `kd_mutex_woken`,
  default 1). A release that finds `SLEEPERS` wakes the first parked task
  and sets `WOKEN`; a release that finds both does nothing more. The first
  parked task sets the flag itself when it starts to spin, and before it
  sleeps again it clears the flag under `wait_lock` and, after a full
  barrier, tries the lock once more: a release that skipped its wakeup
  read the flag with the atomic operation that released the lock, so that
  try sees the release. A first task that leaves the list with the lock
  clears the flag; one that leaves without it (signal, ww back-off) wakes
  the next one and leaves the flag set for it. All flag changes are made
  under `wait_lock`. Before, every release took `wait_lock`, in the mutex's
  own cache line, while any task was parked, to wake a first task that was
  usually woken already and on its way to its CPU or spinning: locktorture
  mutex_lock with 64 writers made 350 000 `wake_up_q()` calls per second
  (ftrace function profiler), 98% of those wakeup passes found `wait_lock`
  taken by another one (kprobe counts), and 15.8% of all samples were in
  that wait (native: 0.3% in its spinlock slow path). With the flag: 3 800 calls per second and
  0.08% of the samples. kdall9, one boot, 3 rounds, `kd_mutex_woken` 1
  against 0, writes per 30 s: mutex_lock 1.30x with 64 writers and 1.85x
  with 128, ww_mutex_lock 1.09x with 64 (128 and rwsem_lock within the
  spread) (`bench/results/kdclaude/kdall-native-20261117-64cpu/`, 8.4).
* `owner` is the **logical** owner (the origin, also for delegated sections).
  `kd_mutex_nested` takes it for `r->task`.
* Signals: while a waiter spins in the queue it does not observe signals
  (bounded by the owner running). Once it parks, `interruptible`/`killable`
  behave like the native mutex (`-EINTR`). A section delegated for a
  `killable` caller is not cancelled by a signal.
* A mutex section that blocks (calls anything that can sleep) is handed back
  to its origin at that call; the origin continues as the ordinary owner.

## 5. Rwsem

* `count`: writer bit, waiting-writer bit, need-wake bit, reader bias. A
  `kd_mutex m` is the queue and the single point where writers wait; **only the
  holder of `m` sleeps on `count`**, so `m.owner` is always the right wake
  target.
* **Writers are delegable** (`kd_down_write`, `_killable`), through the mutex
  queue. The head takes `m`, sets the writer bit and waits for readers to
  drain (`post()`); if draining would need sleep it returns
  `KD_WAIT_SLEEP_HELD` and the stub sleeps for `count` while holding `m`.
* **Readers never delegate, and normally do not queue on `m`**
  (`kd_down_read_admit()`). The fast path reads `count` first and adds the
  reader bias only when no writer bit is set.
  * **A writer is in (`WLOCKED`):** the reader registers (adds its bias)
    and waits for the writer bit to clear. That is the end of the
    writer's session, since the combiner keeps the bit for all the writers
    it serves. The readers registered behind one writer phase enter
    together, and the next writer waits for exactly that batch.
  * **A writer is only waiting (`WWAIT`):** the reader stays out until
    that writer is in, then registers behind it. Registering earlier would
    keep the waiting writer out indefinitely.
  * **The wait is bounded** by `kd_rwsem_rspin_ns` (50 us) and by
    `need_resched()`. After that the reader deregisters and parks on `m`,
    where it can sleep and is not passed by later writers.
  * **Waiting readers do not poll `count`.** They poll a phase counter in
    a cache line of its own (`kd_rwsem_phase()`, 256 counters shared by
    hash of the semaphore address). It changes when a writer leaves with
    readers registered behind it, on a downgrade, and when a queued writer
    gets in; a change only means "look at `count` again". `count` is
    written by every reader that enters or leaves, and each poller held a
    shared copy that those writes first had to take away. A reader also
    looks at `count` every 64 iterations without a change.
* **Reader phase** (`kd_rwsem_rphase_ns`, default 1000). A queue head that
  finds readers in waits that long per reader it found, at most 50 us,
  before it sets `WWAIT`. Otherwise each reader got one section per writer
  phase and then waited through the next session.
  * Fixed lengths (#59, in-boot alternation, 2 rounds, 20% writes, Mops/s):
    8 workers 4.64 -> 5.80 at 5 us; 32 workers 4.42 -> 5.82 at 20 us; 64
    workers 2.92 -> 4.00 at 30 us; lower again for longer phases; 4 workers
    7.29 -> 7.00 at 5 us.
  * Per reader, 1000 ns (#60, same method): 8 workers 4.68 -> 5.71, 16
    workers 4.69 -> 5.88, 32 workers 4.32 -> 5.63, 64 workers 2.77 -> 3.98,
    4 workers 7.47 -> 7.41; 1% writes at 64 workers 5.53 -> 6.54; c16 with
    20% writes at 8 workers 3.91 -> 4.31, at 64 workers 2.48 -> 2.57.
  * A single reader gets no phase (from #66): in mmap1 it is the tail of
    the previous munmap after its downgrade, and a phase per operation
    cost 12% at 4-32 threads (`bench/results/kdclaude/mmap1-20261115-64cpu/`).
  * It delays a writer by a bounded time per phase. This is a fairness
    change in the area AGENTS.md listed as deferred at the time, made at the user's
    request.
  * Counters: `rd_behind` counts readers admitted behind a writer phase,
    `rd_queue` counts readers that fell back to `m`.
* **NUMA deferral starts late** (`kd_family.numa_after = 32`): a rwsem
  writer session serves the first 32 waiters in queue order and defers
  remote-node waiters only after that (ARCHITECTURE 7).
* **Eras** (ARCHITECTURE 7b, `kernel/kd_era.c`): readers are admitted
  outside the queue, so no order inside a session reaches them. Under
  pressure the rwsem serves one node at a time.
  * Who waits for its node's era: a reader that meets a writer, and a
    writer whose fast path failed. They wait before touching `count`
    again, polling the era word only, for at most twice
    `kd_rwsem_era_ns` (1 ms; the rwlock's bound is 200 us, ARCHITECTURE
    7b), and the wait ends at `need_resched()`.
  * A reader that finds no writer is never held back, and its fast path
    does not look at the era. A check there (whenever two readers were in)
    cost every reader 3-12% on one node and gained nothing across nodes
    (build #81).
  * Not every reader is admitted when a writer session ends: only those of
    the era's node have registered behind it. The readers of the other node
    are still outside, and enter when the era is theirs.
  * `kd_rwsem_post()` supplies what decides whether there is an era: the
    readers the queue head found in, how long they took to leave, and how
    many callers were queued behind it.
  * `kd_down_read_trylock()` and `kd_down_write_trylock()` ignore the era.
* **Downgrade** (`kd_downgrade_write`) is one atomic when called natively.
  Inside a delegated section (`kd_vdown`, default 1) it does not end the
  session:
  * The combiner keeps the write side and goes on executing the read part
    of the section; the write side covers everything the read side
    allows. `kd_up_read()` of the session's rwsem then ends the section as
    a write release would, and the combiner serves the next waiter.
  * If the read part has to be handed back (a frontier such as a TLB
    shootdown or a call that can sleep, or code the translator has not
    learned yet), the downgrade is done for real at that point and the
    origin continues as a reader. The combiner makes no role-exchange
    offer then and takes the write side again as queue head.
  * With `kd_vdown=0` the section is handed back at the downgrade, as
    before build #67, and the session ends there. munmap downgrades on
    every call, so in mmap1 every session then served one waiter.
  * **Measured** (will-it-scale mmap1, threads, 2.7 GHz, #69, in-boot
    alternation, 3 runs; iterations per second, `kd_vdown` 0 -> 1 after
    the translator had learned the read part): 4 threads 271000-294000 ->
    374000-383000, 16 threads 253000-290000 -> 359000-373000, 32 threads
    239000-257000 -> 366000-374000, 64 threads 147000-152000 ->
    304000-325000. Sessions at 32 and 64 threads then run to the batch
    limit, with handbacks near zero. Native in the same boot: 319000-329000,
    285000, 278000-280000 and 150000-152000. Build #71 gives the same
    (`bench/results/kdclaude/tune-20261115-2700MHz/`): kd/Native 1.11-1.26
    at 4 threads, 1.28-1.38 at 8-32, 2.02-2.08 at 64; with `kd_vdown=0`
    0.77-0.83, 0.90-0.96 and 1.00-1.03.
  * **Cost:** other readers of that rwsem wait through the read parts
    instead of sharing them. The counters `vdown` and `vdown_hb` count the
    kept downgrades and those whose read part was handed back.
  * The first seconds after the daemon starts are slower: until the read
    part is learned it is handed back (248000-270000 in the first run).
  * **Fixed failure (2026-11-18, fixed 2026-11-19):** with `__vm_munmap`
    delegated and `kd_vdown=1`, Apache's default configuration left an mm's
    lock with the writer bit set and a reader's bias missing (count `0x5`)
    when its processes stopped; their exiting threads waited for the read
    side forever. Cause: after a nested acquisition inside the read part was
    run by another combiner and the packet came back to continue here
    (`KD_WAIT_RESUMED`), `kd_exec_one()` kept that combiner's verdict, so a
    later miss in the read part was treated as a completed section: no
    downgrade, the origin went on as a reader of a write-held lock, and its
    `up_read` subtracted a bias it never had (ARCHITECTURE.md section 8).
    The release assertions in `kd_rwsem.c` (a write release or downgrade
    without the writer bit, a read release with it) found the place. After
    the fix: 20 of 20 cycles clean; before it every run hung (kdall10 at
    the first stop in 4 of 4, kdall11 at cycle 4, its diagnostic build at
    cycle 5) (`bench/results/kdclaude/appgrid-20261118-64cpu/`, section 8).
* **Write release** (`kd_up_write`) is one locked subtraction, as for the
  mutex.
* **Every holder of `m` spins before it sleeps on `count`**, bounded by
  time (`kd_rwsem_wspin_ns`, 50 us): the writer at the queue head, a parked
  writer that got `m`, and a reader that queued. A holder of `m` that sleeps
  makes every later waiter see an owner off the CPU and park as well, and
  they are then woken one by one. mmap1 hit this behind munmap, whose
  unmap runs as a reader after a downgrade: 0.33 of Native at 4 threads
  before, 0.98 after. Nano rwsem: unchanged at 4-16 workers, 20% writers at
  32 workers +74-87%.
* **Write stealing** (`kd_rwsem_steal`, default 1). While the holder of `m`
  sleeps on `count` (`NEEDWAKE`), a writer that finds no reader and no
  writer in takes the writer bit past it, without `m`
  (`kd_rwsem_write_steal()`); a writer that arrives while readers are still
  in waits up to `kd_rwsem_wspin_ns` for that before it queues.
  * **Why.** A free lock used to be reserved for the sleeping holder of `m`:
    the last reader's release woke it, and until it ran the lock stood idle
    while every other writer was parked behind `m`. munmap makes this the
    usual state of the mmap lock, because it downgrades and then unmaps as a
    reader for milliseconds. A thread whose munmap had just returned waited
    for its next mmap behind all the sleeping writers. will-it-scale
    page_fault3 with 16 threads, kdall13 against the native kernel: mmap
    took 1.6 ms on average against 0.15 ms, the threads were blocked 12.8%
    of the time against 7.7%, the rate was 0.71 of native's; the CPU
    profiles were the same. The native rwsem does not reserve a free lock
    for a sleeping waiter either.
  * **Bound.** A holder of `m` that has slept `kd_rwsem_handoff_ms` (4)
    sets `KD_RWSEM_HANDOFF`; nobody steals after that until it has had the
    lock. Every release while `NEEDWAKE` is set wakes it, as before.
  * **What it leaves alone.** Nothing is stolen from a holder of `m` that is
    awake: it is about to take the lock, and in delegation mode it is the
    combiner the other writers queue behind. Readers see no change: `WWAIT`
    keeps new ones out, and those registered behind a stealing writer enter
    when it leaves.
  * **Measured** (kdall14, no daemon, one boot, stealing off -> on, one 10 s
    run per point; against the native twin kdnat11 in another boot):
    page_fault1 0.75-0.88 -> 1.00-1.01 of native at 4-16 threads,
    page_fault2 0.88-0.97 -> 1.00 at 4-60, page_fault3 0.70-0.93 -> 1.00-1.01
    at 4-16; mmap1 and brk1 0.97-1.05 of their rate without it; parked waits
    fall by 50-99% (`bench/results/kdclaude/plain-20261119-64cpu/`).
  * Counters: `wr_steal`, `wr_handoff`.
* **Writers wait asleep when the readers stay long and many writers wait**
  (`kd_rwsem_park_drain_ns`, default 5000; `kd_rwsem_park_queue`, default
  6). Plain mode only: a writer that has to wait and cannot publish parks
  on `m` instead of spinning in the queue when the average time the readers
  of this lock take to leave (the queue heads' measurement for the eras,
  per lock by hash) is above the threshold and, on average, 6 or more
  writers wait behind the one that waits for the readers (spinning ones as
  a queue head finds them, plus the parked ones).
  * **Why.** A queued writer spins for as long as the holder of `m` runs,
    and that holder may only be waiting for readers itself. For the mmap
    lock a queue of spinning writers is worse than idle: every one keeps
    its mm live on a CPU, and the TLB flush each munmap makes in its read
    part has to interrupt all of them. Apache with one process of 60
    threads on kdall15: its threads occupied 34 CPUs, 77% of their time in
    `kd_wait_sleepable()`, at 23 k requests per second; on the native
    kernel, whose writers sleep behind a reader-held lock, 3.5 CPUs and
    31.5 k.
  * **Measured** (kdall16, no daemon, one boot, threshold off / 5 us /
    20 us, mean of 2 runs; native in another boot): Apache single process at
    16 / 32 / 48 / 60 threads 1.05 / 0.93 / 0.76 / 0.71 of native without
    it, 1.10 / 1.27 / 1.32 / 1.31 with 5 us, 1.09 / 0.91 / 0.81 / 0.79 with
    20 us; default configuration 1.23 -> 1.37. will-it-scale mmap1 0.95-0.98
    and brk1 0.90-0.99 of their rate without it (the average crosses the
    threshold at times), page_fault1 and 3 unchanged. LevelDB with a
    thrashing table cache: 0.84-0.92 at 4-8 threads, 1.03-1.11 at 16-60.
  * **Why the second condition.** Parking pays through the CPUs it takes
    out of the mm, and with a few threads there are few to take out while
    every parked wait costs a wakeup: that LevelDB case at 4 threads.
    kdall20, one boot, against native, never / by drain time alone / with
    6 waiting writers: LevelDB at 4, 8, 16, 32 threads 1.06, 1.06, 1.10,
    1.07 / 0.88, 0.98, 1.12, 1.15 / 1.08, 1.09, 1.10, 1.14; Apache single
    process at 16, 32, 60 threads 1.07, 0.89, 0.70 / 1.09, 1.27, 1.28 /
    1.12, 1.24, 1.27; default configuration 1.19 / 1.26 / 1.35; mmap1 and
    brk1 at 8-32 threads 1.00-1.06 / 0.96-1.08 / 0.97-1.08. The parked
    writers have to be counted: with the spinning ones alone the average
    falls as soon as parking begins and ends it (Apache at 60 threads
    0.78).
  * A parked writer that gets `m` reports the same measurements as a queue
    head, so the average stays current when everybody parks.
* **A write handover touches no line the native one does not** (since
  2026-11-20). The queue head's era measurements (the walk over the nodes
  behind it, the store into the averages) are taken at one acquisition in
  `kd_rw_era_sample` (16) per CPU, as for the rwlock, and the readers'
  phase counter is written only while a reader waits
  (`kd_rwsem_phases[].waiters`). Before, every writer took three such
  lines from the one before it. fio with N jobs writing one tmpfs file
  (inode rwsem, writers only), without delegation against native: 0.82,
  0.86, 0.90, 0.89, 0.87 at 4, 16, 32, 48, 64 jobs before; 1.19, 1.17,
  1.07, 1.19, 1.18 after (kdall23, with the era threshold below).
* **Eras for writers alone** (`kd_rw_era_press` 190, was 225). A queue head
  counts at most two callers behind it, so writers alone reach a pressure
  of 2.0 and never met 2.25 except by accident; with sampled measurements
  the accident stopped and mmap1 and brk1 lost their lead across the nodes
  (1.2 instead of 1.9-2.0 of native at 48-60 threads, kdall22). With 190:
  mmap1 1.94 / 2.02, brk1 1.84 / 2.06 at 48 / 60 threads without the
  daemon; nano rwsem with writers only 1.81 / 2.00 (1.18 / 1.20 with 225);
  the mixed read-write profiles of both families and the rwlock with
  writers only are unchanged (`data/n20-press.md` of the plain-path
  round).
* Writers publish whenever they can; there is no plain mode for the writer
  queue (ARCHITECTURE 7a).
* A nested rwsem writer acquire inside a section is queued and spun for like
  any nested lock while its holder runs, and handed back with the call
  pending once it would need to sleep.

## 6. Semantics that differ from the native locks

| Topic | Native | kdlock |
| --- | --- | --- |
| Spin fairness | qspinlock pending bit + MCS | the same |
| Who runs a contended section | its own task | its own task in plain mode; the queue head's CPU in delegation mode, if an image exists |
| Who serves the queue after a section is handed back (mutex, rwsem writer) | n/a | the task it was handed back to, when it releases (role exchange) |
| RCU read-side depth during a delegated section | origin's | executor's, carried over to the origin |
| Mutex handoff to a parked waiter | lock never free in between | released, then taken again for the waiter if nobody was faster |
| Preempt count / IF during a delegated section | origin's | executor's, with the origin's logical IF and a transferred count |
| Per-CPU data accessed in a section | origin's CPU | executor's CPU (except the three task-identity symbols) |
| Mutex waiting | optimistic spin then sleep | MCS spin while owner runs, then park; handoff flag |
| Spin waiters in IRQ context | normal | never published, plain queue |
| Recursive lock of one object | deadlock | deadlock |
| `ww_mutex` deadlock avoidance | wound-wait or wait-die per class | wait-die for every class; callers see the same `-EDEADLK` / `-EALREADY` contract |
| `rt_mutex`, lockdep, PREEMPT_RT, debug locks | supported | `rt_mutex` is untouched (it does not use the replaced types); Kconfig refuses RT, lockdep and lock debugging |

## 6a. What the role exchange costs and gains

A/B in one boot (`kd_xchg` 0 against every family offering; build #37, three
rounds, medians, Mops; bodies in which every sixteenth write section is
handed back). `bench/results/kdclaude/probes-20261112/ab37xchg.jsonl`.

| Workers | mutex | rwsem writer | rwlock writer | spinlock |
| ---: | --- | --- | --- | --- |
| 4 | 3.118 → 3.116 | 2.646 → 2.618 | 3.249 → 3.235 | 4.436 → 4.435 |
| 8 | 3.066 → 2.934 (−4%) | 3.258 → 3.111 (−5%, ranges overlap) | 4.177 → 4.070 (−3%) | 4.601 → 4.512 (−2%) |
| 16 | 2.980 → 2.843 (−5%) | 2.552 → 3.049 (+19%) | 4.460 → 4.247 (−5%) | 4.591 → 4.391 (−4%) |
| 32 | 1.476 → 1.627 (+10%) | 1.037 → 1.028 | 2.560 → 2.686 (+5%) | 2.470 → 2.417 (−2%) |

The default (`kd_xchg=1`) therefore offers only for mutex and rwsem writer:
that is where a section can block, and where the alternative is a combiner
that ends up sleeping with the queue in its hands. The spinlock only lost.
These bodies hand back 6% of their sections; a site that hands back rarely
sees neither effect.

## 7. Tunables

| Name | Default | Meaning |
| --- | --- | --- |
| `kd_batch` (core param, 0644) | 1024 | executions (served + passed over) per wait (ARCHITECTURE 7); bounds the combiner's own wait and, with NUMA order, the delay of the other node's waiters; 1024 until build #68, 4096 from then to kdall43 / kdnat25, 1024 again since kdall44 / kdnat26 (tail latency, nano-ncs-20261127-60cpu) |
| `kd_prefetch` (core param, 0644) | 1 | a combining session requests the next waiter's node and packet while the current section runs (spin class) and its packet after it (both classes); 0: neither, for ablation measurements (the sleepable class still announces its next waiter). Since kdall44 / kdnat25 |
| `kd_deleg_sticky_depth` (core param, 0644) | 1 | with `kd_deleg_sticky`, the waiters a contended head of a hot lock must find behind it to enter or keep delegation mode (1-8). Since kdall44 / kdnat25 |
| `kd_vdown` (core param, 0644) | 1 | a downgrade in a delegated rwsem section keeps the write side and the session goes on (section 5); 0: handed back |
| `kd_cldemote` (core param, 0644) | 3 | bits: a queued spin-class waiter demotes 1 its packet, 2 its stack top (CLDEMOTE); 16 and 32 the same for the sleepable class (ARCHITECTURE 4.2) |
| `kd_numa` (core param, 0644) | 1 | NUMA-ordered sessions |
| `kd_numa_after` (core param, 0644) | 32 | rwsem: waiters a session serves in queue order before it defers other nodes' (ARCHITECTURE 7) |
| `kd_numa_plain` (core param, 0644) | 16 | mutex and rwsem writer queue in plain mode: how often a waiter may be passed by a queue head that moves a waiter of its own node to the front (at most 255); 0: arrival order (ARCHITECTURE 7a) |
| `kd_rw_era_session` (core param, 0644) | 1 | rwsem: a combining session keeps its node's era fresh every 64 sections and ends when another node has taken the era over (kdall41, ARCHITECTURE 7b); 0: eras come from the queue heads' measurements only, as up to kdall40 |
| `kd_rw_era_ns` (core param, 0644) | 200000 | rwlock: the era bound (a waiter waits at most twice this); 0: no eras in either family, and the queue heads measure nothing (ARCHITECTURE 7b) |
| `kd_rwsem_era_ns` (core param, 0644) | 1000000 | rwsem: the era bound; 0: use `kd_rw_era_ns` (ARCHITECTURE 7b) |
| `kd_rw_era_sample` (core param, 0644) | 16 | rwlock: a CPU's queue heads take the era measurements at one write acquisition in this many (section 3); 1: at every one |
| `kd_rw_era_press` (core param, 0644) | 190 (225 until 2026-11-20: writers alone, counted two deep, never reached it reliably) | hundredths of a caller: average company a queue-head writer must find (readers in + up to 2 queued behind) for an era to start or be renewed |
| `kd_rw_era_drain_ns` (core param, 0644) | 5000 | no era while the readers a queue head finds take longer than this to leave, on average |
| `kd_rw_era_dbg_drain`, `kd_rw_era_dbg_press` (0444) | - | the last averages a queue head computed (ns; sixteenths of a caller) |
| `kd_rwsem_rspin_ns` (core param, 0644) | 50000 | how long a rwsem reader waits outside `m` before it queues there |
| `kd_rwsem_steal` (core param, 0644) | 1 | rwsem: a running writer takes a free lock past a holder of `m` that sleeps on `count` (section 5); 0: the lock waits for the sleeper |
| `kd_rwsem_handoff_ms` (core param, 0644) | 4 | how long a sleeping holder of `m` lets writers steal before it forbids it |
| `kd_rwsem_park_drain_ns` (core param, 0644) | 5000 | rwsem, plain mode: a waiting writer parks instead of spinning in the queue while the readers of the lock take longer than this to leave, on average (section 5); 0: never |
| `kd_rwsem_park_queue` (core param, 0644) | 6 | ... and this many writers wait behind the one waiting for the readers, on average (spinning and parked); 0: the drain time alone decides |
| `kd_rwsem_rphase_ns` (core param, 0644) | 1000 | time per reader found in that a rwsem queue head leaves the readers before it closes the read side (at most 50 us); 0: none |
| `kd_handoff_running` (core param, 0644) | 1 | mutex handoff only to a parked waiter that is running; 0: also to a sleeping one |
| `kd_mutex_woken` (core param, 0644) | 1 | mutex: a release does not wake a first parked waiter that is awake already (`KD_QF_WOKEN`); 0: the flag is no longer set, and every release with parked waiters wakes the first one |
| `kd_adapt` (core param, 0644) | 1 | plain mode below the queue depths that follow; 0: always delegation mode |
| `kd_deleg_enter` (core param, 0644) | 6 | spinlock: waiters behind a queue head that count as high contention (with `kd_deleg_numa` 1, one of them of another node) |
| `kd_deleg_numa` (core param, 0644) | 0 | spinlock: 1: ... and only if one of them is on another NUMA node than the queue head (the default up to kdall38); 0: by depth alone |
| `kd_deleg_enter_sleep` (core param, 0644) | 3 | the same for a mutex, and for the queue of rwsem and rwlock writers |
| `kd_deleg_streak` (core param, 0644) | 3 | samples of high contention in a row (per lock, `kd_hot_note()`) before a spinlock or mutex switches to delegation mode and before rwsem and rwlock writers offer their sections; as many low samples in a row stop the writers again. Up to kdall29 the first deep sample switched, and rwsem and rwlock writers offered at any contention |
| `kd_deleg_exit` (core param, 0644) | 2 | a session leaves delegation mode with fewer waiters queued behind it |
| `kd_deleg_rehot` (core param, 0644) | 10 | ms: a spinlock or mutex that is still hot (entered delegation, not yet `kd_deleg_streak` shallow samples in a row since) and had a deep sample within this time re-enters delegation on its first deep sample; 0: always `kd_deleg_streak` samples. A spinlock's mode lives in its holder's lock byte and is lost whenever its queue drains (SQLite readers: about 3 500 re-entries a second at 60 processes; `bench/results/kdclaude/analysis-20261125-60cpu/`). Since kdall42 |
| `kd_deleg_cool` (core param, 0644) | 64 | shallow samples in a row that turn a hot lock cold again (at least `kd_deleg_streak`, at most 255); up to kdall42 `kd_deleg_streak` (3). Since kdall43 |
| `kd_deleg_sticky` (core param, 0644) | 1 | while a spinlock or mutex is hot, every contended queue head (not one in `KD_PROBE_PERIOD`) enters delegation mode as soon as one waiter is queued behind it, and a session keeps the mode when its queue gets short (a shallow sample is counted instead). 0: as up to kdall42. A lock gets hot only after `kd_deleg_streak` deep samples in a row, so a lock that is never deeply contended stays plain. Reason: SQLite readers left their lock plain most of the time at 16-32 processes (`bench/results/kdclaude/analysis-20261125-60cpu/` 9.4). Since kdall43 |
| `kd_xchg` (core param, 0644) | 1 | role exchange after a handback: 0 never, 1 mutex and rwsem writer, 2 every family |
| `KD_PROBE_PERIOD` / `KD_VOTE_PERIOD` | 128 / 32 | contended acquisitions per depth sample in plain mode / sections per sample in a session |
| `KD_MAX_NODES` | 4 | queue nodes per CPU and class |
| `KD_MAX_ROOTS` / `KD_MAX_DEPTH` | 4 / 3 | nesting bounds |
| `KD_REQ_THRESHOLD` | 64 | contended waits before a site is requested |
| `KD_MISS_BUDGET` | 64 | learning reports per image |
| `KD_SITE_WINDOW` | 256 | executions between usefulness checks |
