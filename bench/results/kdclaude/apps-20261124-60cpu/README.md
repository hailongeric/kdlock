# Application candidates beyond LevelDB and Apache (2026-11-24, 60 CPUs)

The user asked (2026-11-24) for more applications with kdlock speedups.
`macro.sh`: filebench fileserver, varmail, webserver, webproxy (one
process, N threads, tmpfs), memcached + memtier, pgbench select-only and
simple-update, dbench, blogbench, sysbench mutex and threads (cases.sh
groups) and Metis wrmem (app_grid.sh), at 1 8 16 32 48 60 workers. Native on
`kdnat22` with perf profiles at 60 workers (mc1n), kd off / two learning
passes / kd on on `kdall41` (mc1), one run per point; `data/tables.md`
(`tables.py`), points `data/runs.txt`, steps `data/steps.txt`, native
profiles `data/prof-native/`.

The user then asked (same day) for real applications rather than workload
generators: filebench, dbench, blogbench and sysbench are generators;
memcached, PostgreSQL and Metis are applications (driven by memtier and
pgbench). The real-application screening is in
`../realapps-20261124-60cpu/`.

## Where native loses with more workers, and kd

| case | N | native | kd off | kd on | off/nat | on/nat | on/off | delegated | handback | sections/session |
|---|---|---|---|---|---|---|---|---|---|---|
| filebench-fileserver | 8 | 3.947e+05 | 4.001e+05 | 3.93e+05 | 1.01 | 1.00 | 0.98 | 0 | 0 | - |
| filebench-fileserver | 32 | 4.379e+05 | 4.4e+05 | 4.533e+05 | 1.00 | 1.04 | 1.03 | 12408476 | 0 | 26 |
| filebench-fileserver | 48 | 4.236e+05 | 4.157e+05 | 4.544e+05 | 0.98 | 1.07 | 1.09 | 14623026 | 0 | 69 |
| filebench-fileserver | 60 | 3.858e+05 | 3.958e+05 | 4.368e+05 | 1.03 | 1.13 | 1.10 | 14936097 | 0 | 91 |
| filebench-varmail | 8 | 6.906e+05 | 6.795e+05 | 6.845e+05 | 0.98 | 0.99 | 1.01 | 0 | 0 | - |
| filebench-varmail | 16 | 6.819e+05 | 7.059e+05 | 6.916e+05 | 1.04 | 1.01 | 0.98 | 538100 | 0 | 8 |
| filebench-varmail | 32 | 6.858e+05 | 7.004e+05 | 8.299e+05 | 1.02 | 1.21 | 1.18 | 19359006 | 0 | 55 |
| filebench-varmail | 48 | 6.674e+05 | 6.756e+05 | 9.718e+05 | 1.01 | 1.46 | 1.44 | 23692062 | 0 | 201 |
| filebench-varmail | 60 | 6.27e+05 | 6.592e+05 | 0 | 1.05 | - | - | 7198013 | 0 | 266 |
| filebench-webproxy | 8 | 5.893e+05 | 5.741e+05 | 5.986e+05 | 0.97 | 1.02 | 1.04 | 2 | 0 | 1 |
| filebench-webproxy | 32 | 5.887e+05 | 5.858e+05 | 6.853e+05 | 1.00 | 1.16 | 1.17 | 19187573 | 0 | 50 |
| filebench-webproxy | 48 | 5.542e+05 | 5.748e+05 | 7.985e+05 | 1.04 | 1.44 | 1.39 | 24023848 | 0 | 231 |
| filebench-webproxy | 60 | 5.273e+05 | 5.593e+05 | 7.846e+05 | 1.06 | 1.49 | 1.40 | 23629240 | 0 | 264 |
| filebench-webserver | 8 | 7.697e+05 | 7.686e+05 | 7.456e+05 | 1.00 | 0.97 | 0.97 | 0 | 0 | - |
| filebench-webserver | 32 | 7.234e+05 | 7.466e+05 | 9.525e+05 | 1.03 | 1.32 | 1.28 | 21503231 | 0 | 57 |
| filebench-webserver | 48 | 7.255e+05 | 7.247e+05 | 1.046e+06 | 1.00 | 1.44 | 1.44 | 24578362 | 0 | 142 |
| filebench-webserver | 60 | 6.736e+05 | 7.166e+05 | 1.027e+06 | 1.06 | 1.52 | 1.43 | 24017785 | 0 | 145 |
| memcached | 8 | 4.509e+05 | 4.73e+05 | 5.006e+05 | 1.05 | 1.11 | 1.06 | 0 | 0 | - |
| memcached | 32 | 1.674e+06 | 1.668e+06 | 1.733e+06 | 1.00 | 1.04 | 1.04 | 3 | 0 | 3 |
| memcached | 48 | 2.094e+06 | 2.127e+06 | 2.143e+06 | 1.02 | 1.02 | 1.01 | 206 | 0 | 4 |
| memcached | 60 | 1.875e+06 | 1.852e+06 | 1.977e+06 | 0.99 | 1.05 | 1.07 | 1250 | 0 | 4 |
| metis wrmem | 8 | 14.04 | 14.02 | 14.1 | 1.00 | 1.00 | 0.99 | 4 | 0 | 2 |
| metis wrmem | 32 | 7.708 | 7.416 | 7.662 | 1.04 | 1.01 | 0.97 | 0 | 0 | - |
| metis wrmem | 48 | 6.67 | 6.388 | 6.483 | 1.04 | 1.03 | 0.99 | 4 | 270 | 0 |
| metis wrmem | 60 | 6.455 | 6.22 | 6.233 | 1.04 | 1.04 | 1.00 | 0 | 519 | 0 |
| pgbench-select | 8 | 2.292e+05 | 2.305e+05 | 2.291e+05 | 1.01 | 1.00 | 0.99 | 2 | 0 | 2 |
| pgbench-select | 32 | 8.658e+05 | 8.692e+05 | 8.695e+05 | 1.00 | 1.00 | 1.00 | 6 | 0 | 1 |
| pgbench-select | 48 | 1.012e+06 | 1.023e+06 | 1.028e+06 | 1.01 | 1.02 | 1.01 | 10 | 0 | 1 |
| pgbench-select | 60 | 2.035e+06 | 2.054e+06 | 2.04e+06 | 1.01 | 1.00 | 0.99 | 1 | 0 | 1 |
| pgbench-update | 8 | 5.631e+04 | 5.631e+04 | 5.63e+04 | 1.00 | 1.00 | 1.00 | 3 | 0 | 3 |
| pgbench-update | 32 | 1.92e+05 | 1.92e+05 | 1.93e+05 | 1.00 | 1.00 | 1.01 | 2 | 0 | 1 |
| pgbench-update | 48 | 2.012e+05 | 2.019e+05 | 2.032e+05 | 1.00 | 1.01 | 1.01 | 2 | 0 | 2 |
| pgbench-update | 60 | 2.198e+05 | 2.253e+05 | 2.287e+05 | 1.02 | 1.04 | 1.01 | 0 | 0 | - |
| sysbench-threads | 8 | 6708 | 7025 | 7626 | 1.05 | 1.14 | 1.09 | 0 | 0 | - |
| sysbench-threads | 32 | 6175 | 6191 | 7444 | 1.00 | 1.21 | 1.20 | 22385465 | 0 | 89 |
| sysbench-threads | 48 | 5730 | 6068 | 5750 | 1.06 | 1.00 | 0.95 | 32581924 | 0 | 45 |
| sysbench-threads | 60 | 5572 | 5500 | 5402 | 0.99 | 0.97 | 0.98 | 43800251 | 0 | 15 |

* **filebench** (generator): 86 % of native's cycles at 60 workers wait in
  the futex hash-bucket lock (`futex_q_lock`, `futex_wake`; filebench's
  threads synchronise on pthread mutexes). With the futex word read in the
  copy (kdall40), these sections delegate whole (0 handbacks): webserver
  1.32-1.52x native at 32-60 workers, webproxy 1.16-1.49x, varmail 1.21-1.46x
  at 32-48, fileserver 1.04-1.13x. **varmail at 60 workers kd on has no
  value**: filebench stopped its own run after 5-8 s ("flowop createfile2-1
  could not obtain a file ... increase fileset entries"): at that rate the
  1000-file set ran out within the 10-s run; six reruns did the same, no
  kernel message (`data/fb-varmail60-check.txt`). Not a kdlock failure; the
  point needs a larger $nfiles for every mode.
* **sysbench threads** (generator, futex): 1.21x at 32, 0.97-1.00 at 48-60.
* **memcached, pgbench, Metis**: native scales (memcached 0.45 -> 2.1 M ops/s
  at 8-48, pgbench select 27 k -> 2.0 M tps, Metis 73 s -> 6.5 s); their
  time is in their own code and the network stack or PostgreSQL's user-space
  LWLocks, not in kernel locks, and kd is at parity (0.99-1.07).
* dbench and blogbench scale natively and kd is at parity.
