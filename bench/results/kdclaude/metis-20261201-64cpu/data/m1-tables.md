## Wall time (s), mean of the runs (native: m1n, kd: m1)

| N | native | kd off | kd on | off/native speed | on/native speed | on/off speed |
|---|---|---|---|---|---|---|
| 1 | 72.28 | 76.38 | 72.53 | 0.95 | 1.00 | 1.05 |
| 8 | 14.07 | 14.30 | 13.94 | 0.98 | 1.01 | 1.03 |
| 16 | 9.51 | 9.57 | 9.33 | 0.99 | 1.02 | 1.03 |
| 32 | 7.51 | 7.64 | 7.49 | 0.98 | 1.00 | 1.02 |
| 48 | 6.47 | 6.42 | 6.41 | 1.01 | 1.01 | 1.00 |
| 64 | 6.17 | 6.05 | 7.53 | 1.02 | 0.82 | 0.80 |

## kd counters per run (kd on and learning; sums over the runs of a step and N)

| step | N | runs | delegated | sessions | handback | hb_miss | hb_frontier | hb_pinned | offered | plain | head_sleep | parked | wr_steal | wr_handoff | era_gate | era_claim | stop_plain | stop_handoff | stop_budget | mode_enter | site_retry | abandon | no_spin | rd_behind | rd_queue |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| discover | 64 | 1 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 105997 | 4010 | 25100 | 1271 | 0 | 182 | 5 | 0 | 0 | 0 | 0 | 0 | 1 | 600 | 593365 | 17729 |
| learn | 64 | 14 | 5029 | 5458 | 4679 | 2882 | 1797 | 0 | 13814 | 1242455 | 35909 | 418402 | 17645 | 1 | 1713 | 62 | 388 | 221 | 0 | 323 | 7 | 129 | 12159 | 6381001 | 371927 |
| learn | 32 | 2 | 308749 | 7456 | 1 | 0 | 1 | 1 | 319157 | 1304971 | 701 | 17749 | 455 | 0 | 0 | 0 | 3019 | 0 | 1 | 10023 | 0 | 0 | 417 | 657190 | 18207 |
| on | 1 | 1 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 348 | 2 | 4 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 1 | 0 | 2 | 0 | 0 | 0 |
| on | 8 | 2 | 202037 | 41806 | 3 | 0 | 3 | 3 | 277321 | 97365 | 6 | 196 | 7 | 0 | 0 | 0 | 17855 | 0 | 0 | 13687 | 0 | 0 | 32 | 103671 | 205 |
| on | 16 | 2 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 57866 | 113 | 1766 | 56 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 46 | 264418 | 1811 |
| on | 32 | 2 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 64817 | 723 | 13235 | 488 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 1 | 482 | 599226 | 13367 |
| on | 48 | 2 | 0 | 520 | 520 | 200 | 320 | 0 | 665 | 169150 | 3353 | 29433 | 1869 | 0 | 80 | 2 | 1 | 17 | 0 | 0 | 0 | 12 | 1060 | 1070746 | 26265 |
| on | 64 | 2 | 0 | 792 | 792 | 132 | 660 | 0 | 1137 | 160809 | 4800 | 67451 | 2456 | 0 | 51 | 6 | 1 | 49 | 0 | 1 | 1 | 4 | 1680 | 910491 | 61286 |
| sample | 64 | 1 | 0 | 256 | 256 | 50 | 206 | 0 | 466 | 54907 | 2642 | 12255 | 1646 | 0 | 0 | 0 | 0 | 16 | 0 | 0 | 0 | 4 | 445 | 225859 | 8818 |

## Learning, run by run (64 and 32 workers)

| run | N | s | delegated | handback | hb_miss | hb_frontier | offered | plain |
|---|---|---|---|---|---|---|---|---|
| 1 | 64 | 8.98 | 0 | 0 | 0 | 0 | 0 | 93884 |
| 2 | 64 | 7.24 | 0 | 279 | 279 | 0 | 517 | 89466 |
| 3 | 64 | 7.56 | 0 | 512 | 512 | 0 | 972 | 90818 |
| 4 | 64 | 7.44 | 0 | 260 | 260 | 0 | 413 | 89215 |
| 5 | 64 | 7.42 | 0 | 259 | 259 | 0 | 345 | 88333 |
| 6 | 64 | 7.18 | 0 | 263 | 263 | 0 | 337 | 85168 |
| 7 | 64 | 7.13 | 0 | 518 | 518 | 0 | 813 | 84785 |
| 8 | 64 | 7.27 | 0 | 262 | 262 | 0 | 356 | 91242 |
| 9 | 64 | 7.23 | 0 | 262 | 33 | 229 | 397 | 83313 |
| 10 | 64 | 7.17 | 0 | 281 | 33 | 248 | 523 | 93475 |
| 11 | 64 | 7.52 | 0 | 261 | 80 | 181 | 332 | 81054 |
| 12 | 64 | 7.30 | 0 | 537 | 173 | 364 | 738 | 79973 |
| 13 | 32 | 7.83 | 0 | 0 | 0 | 0 | 0 | 1263714 |
| 14 | 32 | 7.96 | 308749 | 1 | 0 | 1 | 319157 | 41257 |
| 15 | 64 | 6.82 | 5029 | 468 | 96 | 372 | 7377 | 90047 |
| 16 | 64 | 6.99 | 0 | 517 | 114 | 403 | 694 | 101682 |

## Daemon log (m1/kdd.log): per site

| site | instructions (last image) | published | events |
|---|---|---|---|
| 0xffffffff817936b7 | 56188 | 19 | handback frontier 2418, miss code 1306, miss ind 64, switched off 23 |
| 0xffffffff81801003 | 4816 | 1 | handback frontier (pinned) 4 |
| 0xffffffff81803bd4 | 44580 | 2 |  |

## Daemon log: where, per site (most frequent first, up to 12 each)

* **0xffffffff817936b7** (0xffffffff817936b7)
  * 2418 x handback frontier at __vma_start_exclude_readers+0x9f
  * 128 x miss code at mas_empty_area_rev+0x0 -> -
  * 128 x miss code at anon_vma_name+0x0 -> -
  * 128 x miss code at anon_vma_interval_tree_remove+0x0 -> -
  * 113 x miss code at mas_update_gap.part.0+0x0 -> -
  * 96 x miss code at vma_adjust_trans_huge+0x0 -> -
  * 82 x miss code at __rb_insert_augmented+0x0 -> -
  * 81 x miss code at unmapped_area_topdown+0x0 -> -
  * 64 x miss code at mas_prev_setup.constprop.0+0x0 -> -
  * 64 x miss code at mas_prev_slot+0x0 -> -
  * 64 x miss ind at security_vm_enough_memory_mm+0x36 -> cap_vm_enough_memory+0x0
  * 64 x miss code at is_mergeable_anon_vma+0x0 -> -
* **0xffffffff81801003** (0xffffffff81801003)
  * 4 x handback frontier (pinned) at __mod_zone_page_state+0x12
