| case | lock | data | 1 | 8 | 16 | 32 | 64 | kd off 64 | kd on 64, runs |
|---|---|---|---|---|---|---|---|---|---|
| wis-dup1 | fd table | rm1 | 0.99 | 1.02 | 1.10 | 1.28 | **2.04** | 1.01 | 2.04-2.06 |
| wisp-fallocate2 | quota | rm1 | 0.99 | 0.92 | 1.18 | 1.09 | **1.85** | 1.07 | 1.84-1.85 |
| wis-pthread_mutex4 | futex bucket | rm1 | 1.00 | 1.21 | 0.98 | 1.07 | **1.28** | 0.96 | 1.26-1.28 |
| vms-mmap-xread-rand-mt | page cache | u3/u3c | 0.99 | 1.15 | 1.02 | 1.14 | **1.73** | 0.98 | - |
| vms-mremap-xread-rand-mt | slab | u3/u3c | 1.02 | 1.06 | 1.04 | 1.16 | **1.25** | 1.21 | - |
| pbe-ctl | epoll mutex | u3/u3c | 1.00 | 1.15 | 1.11 | 1.11 | **1.48** | 1.42 | - |
| api-pipe | pipe mutex | u3/u3c | 1.00 | 1.10 | 1.29 | 1.29 | **1.25** | 1.68 | - |
| api-seek | f_pos_lock | u3/u3c | 1.00 | 2.23 | 2.16 | 1.70 | **1.94** | 1.91 | - |
| wisp-pwrite3 | inode rwsem | rm1 | 1.00 | 1.03 | 1.03 | 1.03 | **1.69** | 1.70 | 1.66-1.70 |
| wis-lock1 (added) | fd table | rm1 | 0.97 | 1.66 | 1.55 | 1.86 | **2.94** | 1.01 | 2.91-2.96 |
| wis-mmap1 (added) | mmap lock | rm1 | 1.00 | 1.12 | 1.01 | 1.11 | **2.39** | 2.57 | 2.05-2.43 |
| wis-brk1 (extra) | mmap lock | rm1 | 0.96 | 0.99 | 1.63 | 1.03 | **2.00** | 2.12 | 1.31-2.04 |
| wis-brk2 (extra) | mmap lock | rm1 | 0.99 | 1.06 | 0.66 | 1.04 | **1.90** | 1.93 | 1.82-1.90 |
| **geomean, the nine of the rule** | | | 1.00 | 1.17 | 1.17 | 1.19 | 1.58 | 1.28 | |
| **geomean, with lock1 and mmap1** | | | 1.00 | 1.20 | 1.19 | 1.24 | 1.74 | 1.34 | |
