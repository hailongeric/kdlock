# brk1 with kd on at half of kd off: the address-space layout, not kd (2026-12-02)

The micro-benchmark curves (`../micro-select-20261201-64cpu` README section
8) had will-it-scale brk1 with kd on at 0.44-0.55 of kd off at 32 and 64
threads (and brk2 at 32), with 6-14 sections delegated: kd off 705 k / 730
k, kd on 382 k / 312 k operations per second. The user asked to look at it.

`brk_ab.sh` b1, kdall44, one fresh boot, brk1 at 32 and 64 threads (6 s),
three rounds per step, every kd counter per run (`data/b1/counters.txt`):
kd off; kd on (the seeded daemon state, the allow lists of the curves);
a daemon with an empty allow list (delegation enabled, no image); kd on
with `__do_sys_brk` denied; kd off again (two rounds).

| step | 32 threads (ops/s) | 64 threads (ops/s) |
|---|---|---|
| kd off | 409 k, 380 k, 707 k | 732 k, 745 k, 748 k |
| kd on | 694 k, 448 k, 716 k | 470 k, 740 k, 406 k |
| empty allow list | 696 k, 755 k, 380 k | 734 k, 396 k, 751 k |
| kd on, brk site denied | 705 k, 389 k, 705 k | 756 k, 481 k, 721 k |
| kd off again | 704 k, 703 k | 738 k, 426 k |

Every step has both: a run is either at about 700-755 k or at about 380-480
k, with or without the daemon, an image or the brk site. The slow runs are
the ones whose writers sleep: `parked` and `head_sleep` about 2 600-5 400
against 300-2 300 in the fast ones, and the waiters queue half as often
(`plain` 5.0-5.9 M against 8.4-8.8 M). Nothing was delegated in the
measured runs (6-16 offers). In the curves kd off happened to run fast at
32 and 64 threads and kd on slow; kd on / kd off 0.43-0.55 there is this
bistability, not delegation or the daemon.

Native brk1 (kdnat26, u3, one run per point): 435 k at 32 and 425 k at 64
threads, i.e. at kd's slow level.

Checks: per-CPU lock bytes 0 of 64, no kernel complaint.

## What decides the regime (the user asked to find and fix it)

kd off throughout (no daemon), kdall44, one boot each step:

1. **Not the writers' parking** (`brk_park.sh` p1, six rounds of three
   settings in turn): parking switched off (`kd_rwsem_park_drain_ns` 10^9)
   still had 2 of 6 slow runs at 32 and at 64 threads; a ten times longer
   spin of the queue holder (`kd_rwsem_wspin_ns` 500 us) gave 6 of 6 fast
   at 64 but still 3 of 6 slow at 32 (`data/p1/settings.txt`). A change
   that made parking use only the lock's own recent reader measurements
   was written and is kept as `drain-own-not-applied.patch`, not applied:
   it is not the cause here.
2. **Not the handoff bound** (`brk_handoff.sh` h1): `kd_rwsem_handoff_ms`
   4, 1, 0 all bimodal, `wr_handoff` about 0 (`data/h1/settings.txt`).
3. **Not sleeping** (`brk_offcpu.sh` o1, `offcpu.bt`): the threads leave
   the CPU 4 000-11 000 times per 6 s run in either regime; at about 100 us
   a wake-up that is under 0.5% of the thread time, not half the rate. Slow
   runs do sleep more (the queue holder on the count 800-1 100 times
   against 0-220, parked writers 3 000-5 000 against 400-2 000), but as a
   consequence.
4. **The sections' own work** (`brk_sample.sh` s1, ksample, eight runs per
   count): in every slow run the CPU time beside the lock wait has the
   maple tree's spanning store and rebalance (`mas_topiary_replace` 0.24%,
   `mas_spanning_rebalance` 0.16%, `mas_wr_spanning_store` 0.11%,
   `mab_mas_cp`, `memcpy`, `__slab_free`), which the fast runs do not
   have: there a brk updates one maple node in place
   (`mas_wr_node_store`). With 93-95% of the CPU time waiting for the lock,
   the section's length sets the rate: 1.39 us per operation fast, 2.5 us
   slow.
5. **The layout decides it** (`brk_layout.sh` l1, 32 threads, alternating):
   with address-space randomisation 3 of 8 runs slow (392 k, 451 k, 457 k),
   under `setarch -R` 8 of 8 fast (667-698 k). Each run is a new process
   whose heap starts at a random address; where the heap's VMA falls in the
   maple tree decides whether every brk (an expand, then a shrink, of that
   VMA) needs a spanning store.

So kd has nothing to fix here: the native kernel runs the same maple tree
code. The fix is in the measurement: will-it-scale runs without
randomisation (`NORAND` in `../micro-select-20261201-64cpu/screen.sh`,
`setarch x86_64 -R`), the same layout for every kernel and run; the
reduced set's will-it-scale cases and brk1/brk2 are measured again that
way (`rm_curves.sh`, three runs per point).
