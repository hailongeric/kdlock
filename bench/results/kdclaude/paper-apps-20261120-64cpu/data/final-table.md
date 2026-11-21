| case | | 4 | 8 | 16 | 32 | 60 |
|---|---|---|---|---|---|---|
| vms-small-allocs | on/native | 1.01 | 1.00 | 1.09 | 1.50 | 2.37 |
| | off/native | 1.01 | 1.01 | 0.89 | 1.26 | 1.52 |
| pbe-ctl | on/native | 0.96 | 1.36 | 1.45 | 1.47 | 2.27 |
| | off/native | 0.93 | 1.03 | 1.04 | 1.03 | 1.33 |
| fsm1d-tmpfs | on/native | 1.02 | 1.20 | 1.77 | 1.89 | 1.90 |
| | off/native | 1.02 | 1.40 | 1.45 | 1.54 | 1.31 |
| vms-mmap-pread-rand-mt | on/native | 1.02 | 1.02 | 1.07 | 1.85 | 1.63 |
| | off/native | 1.02 | 1.01 | 1.09 | 1.15 | 1.05 |
| sng-sockfd | on/native | 0.95 | 0.79 | 0.96 | 1.58 | 1.84 |
| | off/native | 0.99 | 1.00 | 1.00 | 0.99 | 0.97 |
| wis-open2 | on/native | 1.08 | 0.97 | 1.01 | 0.99 | 1.83 |
| | off/native | 1.00 | 1.01 | 0.91 | 1.00 | 1.00 |
| wis-fallocate1 | on/native | 0.99 | 0.98 | 0.98 | 0.98 | 1.79 |
| | off/native | 0.99 | 0.98 | 0.99 | 0.97 | 1.05 |
| ub-execl | on/native | 1.05 | 1.01 | 0.89 | 1.10 | 1.66 |
| | off/native | 1.06 | 1.05 | 0.94 | 1.04 | 1.09 |
| sng-fd-abuse | on/native | 1.06 | 1.01 | 1.01 | 1.50 | 1.56 |
| | off/native | 0.89 | 0.99 | 1.02 | 1.07 | 1.06 |
| sng-netlink-task | on/native | 1.04 | 1.44 | 1.48 | 1.45 | 1.50 |
| | off/native | 1.03 | 1.44 | 1.49 | 1.50 | 1.53 |
| sng-shm | on/native | 1.05 | 1.01 | 0.98 | 1.31 | 1.49 |
| | off/native | 1.03 | 1.01 | 1.03 | 1.07 | 1.02 |
| wis-unlink1 | on/native | 0.97 | 1.07 | 0.91 | 0.99 | 1.45 |
| | off/native | 0.88 | 1.17 | 1.04 | 1.10 | 1.58 |
| pbe-wait | on/native | 0.98 | 1.01 | 1.02 | 1.03 | 1.42 |
| | off/native | 0.92 | 0.95 | 1.05 | 1.05 | 1.43 |
| apache-keepalive | on/native | 0.98 | 1.07 | 1.20 | 1.21 | 1.25 |
| | off/native | 1.01 | 1.02 | 1.21 | 1.25 | 1.31 |
| fsm1d-xfs | on/native | 1.22 | 1.05 | 1.18 | 1.05 | 1.01 |
| | off/native | 1.25 | 1.02 | 1.20 | 1.03 | 1.01 |

under 1.2 at every count: fsm1d-ext4 (1.19), fio-randwrite-shared (1.17), sng-dirmany (1.14), sng-memfd (1.10), vms-lru-file-mmap-read-rand (1.01)
