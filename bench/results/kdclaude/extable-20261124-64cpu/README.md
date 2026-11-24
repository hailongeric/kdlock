# Zero-padded loads in the copy: image exception tables (2026-11-24, 64 CPUs)

kdclaude VM (64 vCPUs, 2 nodes of 32), host A at 3.0 GHz. Kernel
`kdall38` = `kdall37` plus the change below (CONFIG_KDLOCK_STATS on, like
kdall37).

## What changed

An instruction with an exception-table entry is found by its own address,
so its relocated copy had no entry and was a frontier: the section went back
to its origin there. The user asked (2026-11-24) whether the copy may run
such instructions when the fixup does not depend on the CPU or the task, on
condition of no loss in performance or correctness.

**Audit** (`extypes.py` over kdall37's vmlinux, `data/extypes-kdall37.txt`).
Of the entry types whose handler only sets registers and the resume
address, the instructions carrying them are:

| type | entries | instructions (functions) | in the copy? |
|---|---|---|---|
| `EX_TYPE_ZEROPAD` | 11 | `mov` word loads: `d_same_name`, `__d_lookup_rcu`, `link_path_walk`, `full_name_hash`, `hashlen_string`, `__siphash_unaligned` | **yes** |
| `EX_TYPE_DEFAULT` | 13 | shadow-stack writes (`wrussq`), `rdmsr`/`wrmsr`, a segment load, `fwait`, `copy_mc_fragile`, a prefetch | no: CPU or task state |
| `EX_TYPE_FAULT` | 3 | TDX `seamcall` | no |
| `EX_TYPE_IMM_REG` | 89 | futex user-word atomics, segment moves (`__switch_to`), `xsave`/`fxrstor`, EFI thunks | no |
| `EX_TYPE_UACCESS` | 479 | user accesses, `copy_from_kernel_nofault()` | no (user memory; handled as before) |

Only `load_unaligned_zeropad()` qualifies: a word load from kernel memory
whose handler, on a fault at the next page, reads the aligned word below,
shifts it into the destination register and continues at the next
instruction. Kernel mappings are the same on every CPU, and the handler
uses neither the CPU nor the task.

**Mechanism** (TRANSLATOR.md, KERNEL_INTEGRATION.md, INTERFACES.md):

* The translator copies such a `mov` byte for byte and records the copy and
  the position right after it (`Image.ex_entries`). Nothing is added to the
  copy. Translator setting `zeropad_loads` (default true).
* `KD_IOC_IMAGE_LOAD` (ABI 7) carries the entries. The kernel takes the
  type from the original entry, accepts only `EX_TYPE_ZEROPAD`
  (`KD_IOC_FIXUP` reports this), checks that the copy equals the original
  instruction and that the fixup follows it, writes the table into the
  image's tail past its code (32-bit self-relative offsets, as BPF does) and
  lists the image before publishing it.
* `search_exception_tables()` asks `kd_search_extables()` after the
  kernel's, the modules' and BPF's tables (`integration/apply_extable.py`,
  the only core-kernel edit outside the lock API). The list holds only
  images with entries; a freed image leaves it one grace period before its
  memory goes. Fixups taken in images are counted in `img_fixup`.

## Correctness

* `kdall38` checks (`data/kdall38-correctness.txt`): locktorture (mutex
  wake-ups; ww_mutex, mutex, rwsem twice), run_corr plain and delegated
  (246 points each, 0 failed, 0 kernel complaints), test-ww_mutex,
  mm_stress 16/32/64, no complaints. (`stress_inorder_work failed with -35`
  is printed by the ww_mutex selftest on kdall37 too.)
* **`spin_zp`** (new bench body, `zp_check.sh`, `data/zp-*`): every section
  hashes a 3-byte name ending at the last byte of a vmalloc page, so the
  word load faults on the guard page and is fixed up. With workers on both
  nodes (a spinlock delegates only while a waiter of another node is
  queued, `kd_deleg_numa`; 8 workers on node 0 delegate nothing):

| workers | native Mops/s | kd Mops/s (2 runs) | delegated | `img_fixup` | handback | hash mismatches |
|---|---|---|---|---|---|---|
| 8 | 1.512 | 1.525 / 1.524 | 0 | 0 | 0 | 0 |
| 48 | 1.216 | 1.291 / 1.295 | 3 879 195 / 3 934 844 | 3 879 195 / 3 934 844 | 0 | 0 |
| 64 | 1.176 | 1.230 / 1.233 | 3 813 012 / 3 892 968 | 3 813 012 / 3 892 968 | 0 | 0 |

  Every delegated section took its fault and fixup in the copy (`img_fixup`
  = `delegated`), all hashes were right, the kernel log stayed clean.
  `spin_hb` (fixup in `copy_from_kernel_nofault`, handed back) unchanged:
  5.1 M and 3.9 M delegated with 340 k / 261 k handbacks, 0 mismatches.
* Earlier `run_corr` passes never delegated `spin_hb`: its points use at most
  32 workers, all on node 0, since `kd_deleg_numa`. The new `spin_zp` points
  there are likewise plain; `zp_check.sh` uses 48 and 64 workers.

## Performance

**The eight benchmarks** (`analysis.sh f4`, kd off, three learning passes,
kd on, one boot; `data/runs-points.txt`, `data/runs.txt`), next to the
3 GHz kdall37 pass of 2026-11-23 (another boot, `../deleg-analysis-20261123-64cpu/data3/`).
Full table `data/compare.md` (`compare.py`); counters are of the kdall38 "on" point.

| case | N | off f3 | on f3 | on/off f3 | off f4 | on f4 | on/off f4 | delegated | handback | frontier | miss | sections/session |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| apache single | 8 | 5.328e+04 | 5.18e+04 | 0.97 | 5.787e+04 | 5.522e+04 | 0.95 | 219653 | 85 | 85 | 0 | 5 |
| apache single | 16 | 4.571e+04 | 4.56e+04 | 1.00 | 4.951e+04 | 4.719e+04 | 0.95 | 311864 | 114 | 114 | 0 | 7 |
| apache single | 32 | 4.258e+04 | 4.15e+04 | 0.97 | 4.523e+04 | 4.35e+04 | 0.96 | 92982 | 36 | 36 | 0 | 7 |
| apache single | 48 | 4.14e+04 | 4.099e+04 | 0.99 | 4.427e+04 | 4.111e+04 | 0.93 | 99206 | 33 | 33 | 0 | 7 |
| apache single | 64 | 4.085e+04 | 3.919e+04 | 0.96 | 4.295e+04 | 4.086e+04 | 0.95 | 103854 | 38 | 38 | 0 | 7 |
| fio-randwrite-shared | 8 | 1.101e+06 | 1.062e+06 | 0.96 | 1.088e+06 | 1.079e+06 | 0.99 | 0 | 522 | 522 | 0 | 0 |
| fio-randwrite-shared | 16 | 1.061e+06 | 1.081e+06 | 1.02 | 1.094e+06 | 1.067e+06 | 0.98 | 0 | 530 | 530 | 0 | 0 |
| fio-randwrite-shared | 32 | 1.049e+06 | 7.382e+05 | 0.70 | 1.066e+06 | 1.049e+06 | 0.98 | 0 | 822 | 822 | 0 | 0 |
| fio-randwrite-shared | 48 | 9.797e+05 | 9.493e+05 | 0.97 | 9.943e+05 | 9.596e+05 | 0.97 | 0 | 0 | 0 | 0 | - |
| fio-randwrite-shared | 64 | 9.486e+05 | 9.352e+05 | 0.99 | 9.707e+05 | 9.362e+05 | 0.96 | 0 | 0 | 0 | 0 | - |
| fxmark MRDM | 8 | 7.022e+06 | 7.911e+06 | 1.13 | 7.589e+06 | 7.294e+06 | 0.96 | 3078244 | 224 | 216 | 8 | 3335 |
| fxmark MRDM | 16 | 4.472e+06 | 4.733e+06 | 1.06 | 4.45e+06 | 4.724e+06 | 1.06 | 3077900 | 211 | 195 | 16 | 3356 |
| fxmark MRDM | 32 | 4.262e+06 | 4.403e+06 | 1.03 | 4.258e+06 | 4.467e+06 | 1.05 | 3078097 | 207 | 169 | 38 | 3247 |
| fxmark MRDM | 48 | 3.347e+06 | 4.925e+06 | 1.47 | 3.507e+06 | 4.97e+06 | 1.42 | 52881728 | 317 | 241 | 76 | 3922 |
| fxmark MRDM | 64 | 2.905e+06 | 4.009e+06 | 1.38 | 2.964e+06 | 4.073e+06 | 1.37 | 43916480 | 254 | 254 | 0 | 3894 |
| fxmark MWRM | 8 | 3.93e+05 | 3.854e+05 | 0.98 | 3.948e+05 | 3.686e+05 | 0.93 | 2610045 | 4 | 4 | 0 | 2345 |
| fxmark MWRM | 16 | 3.765e+05 | 3.687e+05 | 0.98 | 3.898e+05 | 3.627e+05 | 0.93 | 2692546 | 0 | 0 | 0 | 3205 |
| fxmark MWRM | 32 | 3.426e+05 | 3.372e+05 | 0.98 | 3.516e+05 | 3.317e+05 | 0.94 | 2556214 | 7 | 7 | 0 | 3281 |
| fxmark MWRM | 48 | 3.299e+05 | 3.243e+05 | 0.98 | 3.361e+05 | 3.353e+05 | 1.00 | 2630811 | 155 | 155 | 0 | 129 |
| fxmark MWRM | 64 | 3.138e+05 | 3.086e+05 | 0.98 | 3.214e+05 | 3.378e+05 | 1.05 | 2465505 | 34 | 34 | 0 | 318 |
| leveldb ivm | 8 | 1.146e+05 | 1.268e+05 | 1.11 | 1.289e+05 | 1.298e+05 | 1.01 | 122395 | 770 | 770 | 0 | 2 |
| leveldb ivm | 16 | 1.201e+05 | 1.185e+05 | 0.99 | 1.239e+05 | 1.206e+05 | 0.97 | 831935 | 0 | 0 | 0 | 2 |
| leveldb ivm | 32 | 9.039e+04 | 8.905e+04 | 0.99 | 9.08e+04 | 9.068e+04 | 1.00 | 33360 | 0 | 0 | 0 | 2 |
| leveldb ivm | 48 | 5.81e+04 | 6.408e+04 | 1.10 | 5.784e+04 | 6.106e+04 | 1.06 | 131710 | 853 | 853 | 0 | 2 |
| leveldb ivm | 64 | 5.529e+04 | 5.678e+04 | 1.03 | 5.589e+04 | 5.621e+04 | 1.01 | 202859 | 355 | 355 | 0 | 2 |
| wis brk1 | 8 | 1.015e+06 | 1.243e+06 | 1.22 | 9.217e+05 | 1.218e+06 | 1.32 | 13996211 | 571 | 571 | 0 | 2010 |
| wis brk1 | 16 | 7.505e+05 | 1.184e+06 | 1.58 | 8.452e+05 | 1.106e+06 | 1.31 | 13209303 | 184 | 184 | 0 | 3281 |
| wis brk1 | 32 | 6.926e+05 | 1.062e+06 | 1.53 | 6.906e+05 | 1.136e+06 | 1.65 | 13698127 | 91 | 91 | 0 | 3713 |
| wis brk1 | 48 | 7.354e+05 | 9.273e+05 | 1.26 | 7.545e+05 | 8.765e+05 | 1.16 | 10503154 | 492 | 492 | 0 | 3031 |
| wis brk1 | 64 | 5.664e+05 | 7.503e+05 | 1.32 | 7.436e+05 | 8.507e+05 | 1.14 | 10258461 | 426 | 426 | 0 | 3180 |
| wis lock1 | 8 | 1.083e+07 | 1.088e+07 | 1.00 | 1.094e+07 | 1.058e+07 | 0.97 | 2 | 0 | 0 | 0 | 1 |
| wis lock1 | 16 | 1.139e+07 | 1.089e+07 | 0.96 | 9.507e+06 | 1.016e+07 | 1.07 | 26 | 0 | 0 | 0 | 26 |
| wis lock1 | 32 | 1.034e+07 | 9.932e+06 | 0.96 | 1.074e+07 | 9.996e+06 | 0.93 | 61 | 0 | 0 | 0 | 61 |
| wis lock1 | 48 | 6.799e+06 | 1.859e+07 | 2.73 | 6.021e+06 | 1.809e+07 | 3.00 | 108198530 | 1 | 1 | 0 | 1561 |
| wis lock1 | 64 | 6.087e+06 | 1.845e+07 | 3.03 | 5.838e+06 | 1.869e+07 | 3.20 | 111956358 | 2 | 2 | 0 | 2812 |
| wis mmap1 | 8 | 3.279e+05 | 4.132e+05 | 1.26 | 3.328e+05 | 4.079e+05 | 1.23 | 9769623 | 1114 | 1114 | 0 | 2609 |
| wis mmap1 | 16 | 3.356e+05 | 4.15e+05 | 1.24 | 3.406e+05 | 4.179e+05 | 1.23 | 10042282 | 583 | 583 | 0 | 3083 |
| wis mmap1 | 32 | 3.08e+05 | 3.873e+05 | 1.26 | 3.102e+05 | 3.895e+05 | 1.26 | 9383674 | 369 | 369 | 0 | 3294 |
| wis mmap1 | 48 | 3.401e+05 | 3.365e+05 | 0.99 | 3.492e+05 | 3.303e+05 | 0.95 | 7971625 | 614 | 614 | 0 | 2741 |
| wis mmap1 | 64 | 3.32e+05 | 3.167e+05 | 0.95 | 3.367e+05 | 3.209e+05 | 0.95 | 7712049 | 491 | 491 | 0 | 2954 |
| wis mmap2 | 8 | 3.162e+05 | 3.876e+05 | 1.23 | 3.198e+05 | 3.894e+05 | 1.22 | 9364659 | 663 | 657 | 6 | 3103 |
| wis mmap2 | 16 | 3.599e+05 | 4.084e+05 | 1.13 | 3.667e+05 | 4.077e+05 | 1.11 | 9781141 | 269 | 249 | 20 | 3604 |
| wis mmap2 | 32 | 3.572e+05 | 3.855e+05 | 1.08 | 3.552e+05 | 3.841e+05 | 1.08 | 9222740 | 146 | 137 | 9 | 3780 |
| wis mmap2 | 48 | 3.823e+05 | 3.199e+05 | 0.84 | 3.822e+05 | 3.269e+05 | 0.86 | 7853168 | 485 | 467 | 18 | 3185 |
| wis mmap2 | 64 | 3.661e+05 | 3.15e+05 | 0.86 | 3.713e+05 | 3.102e+05 | 0.84 | 7570081 | 509 | 501 | 8 | 3064 |

Every case except MWRM is within the spread of single runs across boots
(brk1's kd off moved by up to 30 % between the boots; fio's 0.70 at 32
workers on kdall37 was an outlier, 0.98 now). MWRM is the case the change
reaches: on kdall37 its rename sections were handed back at `d_same_name`
(784 per point at 8 workers, then the site was switched off, 0 delegated at
16-32); now they delegate whole, 2.5-2.8 M per point with 0-224 handbacks.

**MWRM A/B in one boot** (`mwrm_ab.sh mw1`, `data/mwrm-ab-*.txt`): kd off,
A = zero-padded loads in the copy, B = translator `zeropad_loads` false
(handed back, as on kdall37); A and B each learned first with their own
state; two rounds of off, A, B; 10 s per point; ops/s.

| N | off (2 runs) | A (2 runs) | B (2 runs) | A/off | B/off | **A/B** | A delegated (handback) | B delegated (handback) |
|---|---|---|---|---|---|---|---|---|
| 8 | 386589 / 383688 | 359630 / 363269 | 381085 / 377685 | 0.938 | 0.985 | **0.953** | 2.58 M (63) / 2.81 M (172) | 0 (784) / 0 (786) |
| 16 | 380149 / 381190 | 356906 / 359954 | 372586 / 370807 | 0.942 | 0.976 | **0.964** | 2.83 M (61) / 2.79 M (167) | 0 (0) / 0 (0) |
| 32 | 345029 / 346787 | 331333 / 332389 | 343525 / 342718 | 0.959 | 0.992 | **0.967** | 2.53 M (45) / 2.59 M (35) | 0 (0) / 0 (0) |
| 48 | 324969 / 326242 | 333980 / 335121 | 322462 / 324939 | 1.027 | 0.994 | **1.034** | 2.37 M (224) / 2.49 M (80) | 0.51 M (0) / 0.42 M (0) |
| 64 | 313113 / 310226 | 329927 / 336699 | 310264 / 310183 | 1.069 | 0.995 | **1.074** | 1.95 M (137) / 2.35 M (27) | 0.50 M (0) / 0.68 M (0) |

The copy of the load costs nothing (byte for byte, no added instruction;
no fixup was taken in MWRM, `img_fixup` unchanged). What changes is that
MWRM's rename sections now delegate: across both nodes (48, 64) that gains
3-7 % over B, on one node (8-32 workers) it loses 3.5-5 %, where B hands
back at once and the site is switched off. This is the delegation policy
for a long sleepable-lock section on one node, not the fixup mechanism; a
spinlock already delegates only with a waiter of another node queued
(`kd_deleg_numa`), the rwsem writer of `lock_rename()` does not.

**Repeated from kernels without images** (2026-11-24, kdall40, `mwrm_ab.sh mw2`,
`data/mwrm-ab2-*.txt`). A daemon that exits leaves its images published, and
the next daemon runs them for every site it does not publish itself
(`bench/vm/kd_drop_sites.py`); in mw1 the B runs could have run A's images.
mw2 unpublishes every site and warms its configuration up before each
delegated run:

| N | off (2 runs) | A (2 runs) | B (2 runs) | A/off | B/off | **A/B** | A delegated (handback) | B delegated (handback) |
|---|---|---|---|---|---|---|---|---|
| 8 | 368697 / 367471 | 348079 / 345467 | 367897 / 368857 | 0.942 | 1.001 | **0.941** | 2.66 M (150) / 2.78 M (134) | 0 (786) / 0 (786) |
| 16 | 365906 / 363739 | 339694 / 343068 | 355024 / 359268 | 0.936 | 0.979 | **0.956** | 2.82 M (242) / 2.80 M (144) | 324 (0) / 333 (0) |
| 32 | 342981 / 339556 | 329312 / 330087 | 345228 / 346275 | 0.966 | 1.013 | **0.954** | 2.57 M (103) / 2.87 M (23) | 0.12 M (0) / 84590 (0) |
| 48 | 319172 / 321252 | 327280 / 325858 | 322427 / 320751 | 1.020 | 1.004 | **1.015** | 2.31 M (121) / 2.41 M (25) | 0.34 M (0) / 0.45 M (0) |
| 64 | 312324 / 311910 | 322630 / 327008 | 308195 / 310071 | 1.041 | 0.990 | **1.051** | 2.75 M (93) / 2.71 M (31) | 0.88 M (0) / 0.42 M (0) |

The same picture as mw1: 0.94-0.96 of handing back on one node, 1.02-1.05
across nodes.

## Files

| file | content |
|---|---|
| `extypes.py`, `data/extypes-kdall37.txt` | the audit of exception-table types |
| `zp_check.sh`, `data/zp-*` | the `spin_zp` check (k38b: workers on both nodes) |
| `compare.py`, `data/compare.md`, `data/runs-points.txt`, `data/runs.txt` | the eight benchmarks on kdall38 against kdall37 |
| `mwrm_ab.sh`, `data/mwrm-ab-points.txt`, `data/mwrm-ab-steps.txt` | MWRM A/B in one boot (mw1, kdall38) |
| `data/mwrm-ab2-points.txt`, `data/mwrm-ab2-steps.txt` | the same from kernels without images (mw2, kdall40) |
| `data/kdall38-correctness.txt`, `data/kdall38-corr-tails.txt` | the correctness checks |
