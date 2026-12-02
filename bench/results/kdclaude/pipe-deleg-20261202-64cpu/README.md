# User copies in sleepable sections: the pipe mutex, f_pos_lock, the inode rwsem (2026-12-02)

In the reduced micro set (`../micro-select-20261201-64cpu` section 10) the
pipe mutex lost with delegation: api_stress pipe at 0.74-0.78 of kd off.
This directory has the cause, the change (user copies run in the copy of
a sleepable-class section, and a fault that the native kernel handles is
taken by the origin), its checks, and what it did to the three cases
whose sections copy user memory.

## 1. Why the pipe lost (p1, kdall44, `pipe_ab.sh`)

`kd_adapt` 0 and `kd_deleg_sticky` 0 changed nothing. The pipe's read and
write sites handed every section back at the guard in front of their first
user access (`_copy_from_iter+0x73`, `_copy_to_iter+0x88`, exit 0x206): a
sleepable-class section's user access was the origin's to make whenever a
fault there would be handled natively, which is always for a pipe. The
kernel switched the two sites off, half of the waiters queued plainly, and
the other two sites of the mutex (`pipe_ioctl`, `pipe_fcntl`) delegated
alone in sessions of 1.8 sections: 2.2 M sections per run for a loss of a
quarter.

## 2. The change (kdall45, ABI 9; commit `3ef6ceee`)

TRANSLATOR.md, "User accesses whose fault the native kernel handles", has
the mechanism and the argument why the access is the origin's. In short: a
sleepable-class image's guard tests only the origin's address space and
protection keys; each user-access instruction has a restart stub; on a
fault that the native kernel would handle (`kd_user_fault_restarts()`) the
origin gets the section back at the faulting instruction with the
registers of the fault and takes the fault itself; otherwise the copy takes
the fixup as the native kernel does. Spin-class images are unchanged.
Also: `rdpkru` guarded, `wrpkru` a frontier, a `popfq` that sets AC
guarded, a packet with AC set not run by another task.

## 3. Checks (kdall45; the user asked for the correctness to be confirmed)

**ua1** (`ua_check.sh`, fresh boot), the standard kernel check
(`kdall_check.sh`): locktorture mutex, rwsem and ww_mutex SUCCESS;
`run_corr` plain 246 points and delegated 246 points, 0 failed;
test-ww_mutex passed (with its usual `stress_inorder_work` line);
mm_stress at 16, 32, 64 threads ok; no kernel complaint
(`data/ua1/kdall_check.out`). Two faults of the test itself in ua1's
user-copy steps (the 8-byte seek buffer of `KD_UFAULT` did not cross its
page boundary, so the drop hit memory past the mapping and corrupted the
test process, with kd off as well; setfd at 64 threads ran out of file
descriptors at the default limit) were fixed for ua2.

**ua2** (`ua_check2.sh`, fresh boot; `data/ua2/summary.txt`): 129
api_stress runs, every one "ok", no kernel complaint, per-CPU lock bytes 0
of 64, `hb_region` 0, `done_in_region` 0.

* **Forced faults.** `KD_UFAULT=K` (new in `bench/api_stress.c`): the user
  buffers of the pipe's `write()`/`read()` and of `read()` under
  `f_pos_lock` lie across a page boundary in a shared memfd mapping, and
  every K operations a thread drops a page of one (`MADV_DONTNEED`), in
  turn the source's second page, the destination's second page (the
  kernel's `rep movsb` faults in the middle of the record) and both first
  pages. Records carry a checksum, the seek test accounts for every index,
  and every return value is checked, so a copy cut short, repeated or
  reported as failed fails the run. kd off, kd on (two rounds) at 4, 16,
  64 threads with K = 4 and 16: all ok.
* **Restart stress.** With `kd_site_bad_pct` 100 (no site is switched off)
  and K = 4 and 3, 16 and 64 threads, 10 s each: 16-24% of the pipe's
  delegated sections and 49-67% of the seek test's restarted, 3.9 M
  restarts in all (`user_restart`), all runs ok.
* **In normal runs** a few dozen sections per run restart on real faults
  (26-65 per 6 s of pipe or seek at 64 threads).
* **Unchanged where it should be.** The futex mutex (spin-class sections
  with user accesses) ok, 17.6 M sections delegated, its one fault fixed
  up in the copy, no restart. pwrite3 in processes: 650 sections handed
  back at the guard (another address space), no restart. setfd, ofd,
  xattr ok.

What the checks do not show is covered by the argument only (TRANSLATOR.md):
that AC is never set on an executor with another address space rests on
the kernel calling no lock function with AC set, which objtool enforces at
build time.

## 4. Rates (ua2; kd on and kd with the two sites denied over kd off, median of three 6 s runs, one boot)

| case | threads | kd off | kd on | on/off | two sites denied | denied/off |
|---|---|---|---|---|---|---|
| api_stress pipe | 16 | 748 k | 740 k | 0.99 | 752 k | 1.01 |
| | 32 | 711 k | 781 k | **1.10** | 768 k | **1.08** |
| | 64 | 723 k | 744 k | 1.03 | 740 k | 1.02 |
| api_stress seek (`read()` under `f_pos_lock`) | 16 | 2.21 M | 1.71 M | 0.77 | 2.19 M | 0.99 |
| | 32 | 1.78 M | 1.65 M | 0.93 | 1.80 M | 1.01 |
| | 64 | 1.72 M | 1.46 M | 0.85 | 1.72 M | 1.00 |
| will-it-scale pwrite3, threads (inode rwsem) | 16 | 2.21 M | 1.79 M | 0.81 | 2.25 M | 1.02 |
| | 32 | 2.10 M | 1.68 M | 0.80 | 2.14 M | 1.02 |
| | 64 | 2.05 M | 1.64 M | 0.80 | 2.07 M | 1.01 |

* **The pipe**: the loss is gone (0.74-0.78 before): all four sites
  delegate, 17.7-18.7 M sections per run in sessions of about 1 000, at
  0.99-1.10 of kd off.
* **`read()` under `f_pos_lock` and `write()` under the inode rwsem** now
  delegate (8.7-9.8 M and 19.8-21.4 M sections per run) and lose 7-23%.
  Their sections are the whole system call, mostly on the caller's own
  buffer; running them on one CPU moves that data and saves little. Before
  the change they were handed back at the first user access, their sites
  were switched off, and they ran kd's plain path.
* **Decision (the user, 2026-12-02): the two lock users are taken out of
  the allow lists** (`fdget_pos` in `bench/allow/api.txt`,
  `shmem_file_write_iter` in `bench/allow/lkp.txt`). With them denied in
  the same boot: seek 0.99-1.01, pwrite3 1.01-1.02, the pipe unchanged
  (1.01-1.08).

Open: kd has no measure of whether delegating a site pays; the allow lists
carry that decision.
