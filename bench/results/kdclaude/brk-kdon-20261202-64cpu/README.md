# brk1 with kd on at half of kd off: not kd on, a bistable plain rwsem path (2026-12-02)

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

Open: kd's rwsem write path for brk (the mmap lock) has two stable regimes;
once writers start to sleep (parking, a head that sleeps when the holder
is off its CPU), the wake-ups set the pace. Which of the two a run takes
is not decided by anything measured here. Checks: per-CPU lock bytes 0 of
64, no kernel complaint.
