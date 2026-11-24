# User accesses and futex words in the copy (2026-11-24, kdall40, 60 CPUs)

The user asked (2026-11-24) to let the copy make atomic user accesses and
futex word accesses, with a runtime check at each access that the combiner
runs the waiter's address space and protection keys, and a handback
otherwise. kdall40 implements it (TRANSLATOR.md, "User accesses in the
copy"): a guard in front of every `stac` lets the copy go on only if

1. the executor is a thread of the origin's process (same mm),
2. with the origin's PKRU (recorded when the origin queues), and
3. natively, too, a fault there would not be handled: a spin-class
   section, or the origin's `pagefault_disabled` raised (as
   `futex_get_value_locked()` does). Without this the copy, which runs
   pinned and never handles a user fault, would return -EFAULT where the
   native code pages in and succeeds.

Otherwise the origin continues at the `stac` (`hb_user`). The accesses
carry entries in the image's exception table.

## Correctness

* kdall40 correctness checks clean (`../extable-20261124-64cpu/`'s
  `zp_check.sh k40` and `kdall_check.sh k40`: run_corr plain and delegated
  246 points each, 0 failed; locktorture, test-ww_mutex, mm_stress; no
  kernel complaint). `spin_hb` hands back at a CR4 read now (it used
  `copy_from_kernel_nofault()`, which the copy runs since kdall40).
* `futex mutex` (`bench/futex_shared.c`): a futex mutex around a counter;
  a wrong word read in the kernel loses a wake-up (the run hangs) or a
  count. Every point of every run reports "ok" (count = operations), none
  hung, with up to 30 M sections a point delegated through the guarded
  user read.
* `hb_user` stayed 0: all threads of each benchmark are one process with
  one PKRU, so no guard ever handed back. Per-CPU lock bytes 0 throughout.

## Performance (ua2: one boot, host A at 2.8 GHz, `data2/`)

kd off, A = user accesses in the copy (kdall40's default), B = translator
`user_access` false (`stac` a frontier, as up to kdall39). A and B each
learned three passes with their own state; every delegated run starts from
a kernel without images and warms its own configuration up
(`bench/vm/kd_drop_sites.py`). One run per point.

| case | N | off | A | B | A/off | B/off | **A/B** | A: delegated / handback / per session | B: same | check |
|---|---|---|---|---|---|---|---|---|---|---|
| apache default | 0 | 1.94e+05 | 1.767e+05 | 1.796e+05 | 0.91 | 0.93 | **0.98** | 288825 / 152 / 6 | 268872 / 150 / 6 |  |
| apache single | 8 | 5.735e+04 | 5.39e+04 | 5.226e+04 | 0.94 | 0.91 | **1.03** | 173498 / 78 / 6 | 123714 / 62 / 5 |  |
| apache single | 16 | 4.685e+04 | 4.638e+04 | 4.494e+04 | 0.99 | 0.96 | **1.03** | 220663 / 87 / 8 | 324835 / 130 / 8 |  |
| apache single | 32 | 4.459e+04 | 4.383e+04 | 4.464e+04 | 0.98 | 1.00 | **0.98** | 89441 / 36 / 7 | 9419 / 1 / 8 |  |
| apache single | 48 | 4.368e+04 | 4.25e+04 | 4.232e+04 | 0.97 | 0.97 | **1.00** | 50580 / 11 / 8 | 76767 / 17 / 8 |  |
| apache single | 60 | 4.316e+04 | 4.044e+04 | 4.237e+04 | 0.94 | 0.98 | **0.95** | 139405 / 42 / 7 | 52663 / 13 / 7 |  |
| futex mutex | 8 | 9.006e+06 | 9.125e+06 | 9.336e+06 | 1.01 | 1.04 | **0.98** | 1 / 0 / 1 | 18 / 0 / 2 | ok |
| futex mutex | 16 | 9.124e+06 | 1.027e+07 | 8.071e+06 | 1.13 | 0.88 | **1.27** | 30160510 / 0 / 201 | 6966740 / 522 / 2 | ok |
| futex mutex | 32 | 9.72e+06 | 9.489e+06 | 7.575e+06 | 0.98 | 0.78 | **1.25** | 30487656 / 0 / 319 | 6898365 / 535 / 2 | ok |
| futex mutex | 48 | 7.596e+06 | 9.395e+06 | 8.049e+06 | 1.24 | 1.06 | **1.17** | 27479397 / 0 / 161 | 2668757 / 0 / 1 | ok |
| futex mutex | 60 | 6.778e+06 | 9.456e+06 | 7.204e+06 | 1.40 | 1.06 | **1.31** | 26699937 / 0 / 120 | 2432332 / 0 / 1 | ok |
| futex wait | 8 | 3.851e+06 | 3.741e+06 | 3.753e+06 | 0.97 | 0.97 | **1.00** | 30277205 / 0 / 3737 | 0 / 783 / 0 |  |
| futex wait | 16 | 3.612e+06 | 3.77e+06 | 3.628e+06 | 1.04 | 1.00 | **1.04** | 33821910 / 0 / 4090 | 0 / 0 / - |  |
| futex wait | 32 | 3.524e+06 | 3.566e+06 | 3.216e+06 | 1.01 | 0.91 | **1.11** | 32098465 / 0 / 4091 | 0 / 0 / - |  |
| futex wait | 48 | 2.26e+06 | 3.618e+06 | 2.13e+06 | 1.60 | 0.94 | **1.70** | 32566800 / 0 / 4063 | 0 / 0 / - |  |
| futex wait | 60 | 2.192e+06 | 3.549e+06 | 2.03e+06 | 1.62 | 0.93 | **1.75** | 31942891 / 0 / 4060 | 0 / 0 / - |  |
| leveldb ivm | 8 | 7.523e+04 | 7.354e+04 | 7.351e+04 | 0.98 | 0.98 | **1.00** | 12045 / 775 / 2 | 18453 / 770 / 2 | 106.334us/op 108.779us/op 108.822us/op |
| leveldb ivm | 16 | 9.836e+04 | 9.44e+04 | 9.455e+04 | 0.96 | 0.96 | **1.00** | 707454 / 0 / 2 | 713578 / 0 / 2 | 162.661us/op 169.229us/op 169.501us/op |
| leveldb ivm | 32 | 9.196e+04 | 9.198e+04 | 9.197e+04 | 1.00 | 1.00 | **1.00** | 36733 / 0 / 2 | 14921 / 0 / 2 | 347.922us/op 347.942us/op 347.966us/op |
| leveldb ivm | 48 | 5.778e+04 | 5.763e+04 | 5.803e+04 | 1.00 | 1.00 | **0.99** | 269576 / 1187 / 2 | 278157 / 1168 / 2 | 827.160us/op 830.795us/op 832.920us/op |
| leveldb ivm | 60 | 5.63e+04 | 5.642e+04 | 6.082e+04 | 1.00 | 1.08 | **0.93** | 221522 / 128 / 2 | 0 / 0 / - | 1063.384us/op 1065.803us/op 986.508us/op |
| udp shared | 8 | 1.908e+06 | 1.981e+06 | 1.991e+06 | 1.04 | 1.04 | **1.00** | 0 / 0 / - | 0 / 0 / - | lost=0 |
| udp shared | 16 | 2.549e+06 | 2.472e+06 | 2.556e+06 | 0.97 | 1.00 | **0.97** | 1417393 / 0 / 18 | 1606932 / 0 / 19 | lost=0 |
| udp shared | 32 | 2.81e+06 | 3.236e+06 | 3.178e+06 | 1.15 | 1.13 | **1.02** | 29131466 / 0 / 3925 | 28604386 / 0 / 3942 | lost=0 |
| udp shared | 48 | 1.763e+06 | 3.367e+06 | 3.307e+06 | 1.91 | 1.88 | **1.02** | 30309470 / 0 / 1946 | 29761391 / 0 / 1887 | lost=0 |
| udp shared | 60 | 1.697e+06 | 3.229e+06 | 3.254e+06 | 1.90 | 1.92 | **0.99** | 29071162 / 0 / 3803 | 29302233 / 0 / 3808 | lost=0 |

* **futex**: the read of the futex word under the bucket lock was a
  frontier, so B hands every section back at the `stac` (783 at 8 workers)
  and the site switches off: B is kd off. A delegates every section
  (30-34 M per point, 0 handbacks, about 4 000 sections per session).
  `futex wait` stays at 3.5-3.6 M/s up to 60 workers, where kd off and B
  fall to 2.0-2.2 M/s: A/B 1.70-1.75 at 48-60, 1.11 at 32. `futex mutex`
  (the waits and wakes of a contended user mutex): A/off 1.13 at 16, 0.98
  at 32, 1.24 at 48 and 1.40 at 60; B hands back at the `stac` (522-535 per
  point at 16-32) and falls to 0.78-0.88 of kd off there, so A/B is
  1.17-1.31 at 16-60. Native (kdnat21, other boot): wait 2.12
  M/s, mutex 6.62 M/s at 60; A is 1.67x and 1.43x of that.
* **udp**: no user access inside the lock (the copy to the user buffer is
  after the release), A = B; both 1.9x kd off at 48-60.
* **LevelDB, Apache**: unchanged (A/B 0.93-1.03). Their futex sections
  delegate few at a time (2 and 6-8 per session): LevelDB's threads block
  in its own mutex mostly in user space, and Apache has no dominant lock
  (`../trend-20261124-60cpu/`).

**ua1** (`data1/`) is the first run of the same A/B, without the drops: B's
daemon had switched the futex site off and never published it, and B then
ran A's futex image left in the kernel by A's daemon, so B's futex and udp
columns are A's. A's own numbers there agree with ua2.

## Files

| file | content |
|---|---|
| `ua_ab.sh`, `tables.py` | the A/B and its table |
| `data2/` | ua2: points, steps with counters, table |
| `data1/` | ua1 (B invalid for futex and udp, see above) |
