# Nano with a non-critical section (2026-11-27, kdnat24, 60 CPUs)

The user (2026-11-27): the nano cases had no non-critical section, so every
lock was fastest on one CPU. With work between the operations, throughput
should grow with the CPUs, peak near 4 of them, and then fall to lock
contention.

## Setup

* Kernel `kdnat24`: the native twin of kdall43 (the same kd source,
  `CONFIG_KDLOCK_ALL` off, stats on; output directory `outnat3`). The bench
  module with the TCLock backend (`bench/vm/tcbuild.sh`; TCLock and
  ShflLock from `tclock_backend`, NUMA order on). Host A at 2.8 GHz.
* The non-critical section is `run_nano.py --post`: register-only rounds
  after each unlock (a dependent multiply-add per round, about 1.4 ns; 512
  rounds take 0.72 us). Up to now the nano profiles ran with 64 (spin) or
  256 rounds (0.09 / 0.36 us) and 0 for the hash table.
* Critical sections as before: a linked list of 2, 4 or 8 nodes walked and
  incremented node by node (each node a dependent miss when the holder
  moves), or TCLock's rcuht hash table; rwlock and rwsem writers only.

## Calibration (`ncs_cal.sh` c1, `c1.jsonl`): Native at 1-16 workers

With 0 rounds every profile is fastest at 1 worker and loses 5-50x at 2.
With rounds, Native scales until the lock saturates; the value per profile
puts that near 4 workers (Mops/s, Native):

| profile | post | 1 | 2 | 3 | 4 | 6 | 8 | 16 |
|---|---|---|---|---|---|---|---|---|
| mutex, list of 2 | 0 | 50.2 | 9.7 | 9.8 | 9.9 | 9.8 | 10.1 | 10.0 |
| mutex, list of 2 | 512 | 1.36 | 2.71 | 4.06 | **5.14** | 3.36 | 3.26 | 3.29 |
| spin, list of 8 | 0 | 73.0 | 1.59 | 1.58 | 1.59 | 1.54 | 1.54 | 1.59 |
| spin, list of 8 | 1024 | 0.68 | 1.06 | **1.62** | 1.37 | 1.47 | 1.43 | 1.48 |

Chosen (`run_grid.py`, `NCS_POST`, profiles `*_ncs`): spin lists of 2 / 4 /
8 nodes 640 / 768 / 1536 rounds, spin hash table 768, mutex lists of 2 / 8
512 / 1536, mutex hash table 768, rwlock list of 8 1536, rwsem list of 8
1024.

## Grid (`ncs_grid.sh` g1, `g1.jsonl`)

Native, kd, TCLock (and ShflLock for the spin profiles) alternating at every
point, 1 2 3 4 6 8 16 32 48 60 workers (worker i on CPU i; CPUs 0-29 one
node, 30-59 the other), 2 s per run after 0.5 s warm-up, one round; the
daemon delegates the bench module only. Every data oracle passed (310 runs),
no handback, no kernel complaint, per-CPU lock bytes 0 of 64 before and
after. Mops/s; "deleg" is kd's share of operations that ran delegated.

| profile | backend | 1 | 2 | 3 | 4 | 6 | 8 | 16 | 32 | 48 | 60 |
|---|---|---|---|---|---|---|---|---|---|---|---|
| spin, list of 2 | Native | 1.08 | 2.16 | 3.25 | **4.33** | 3.82 | 4.28 | 4.42 | 4.36 | 2.45 | 2.38 |
| | kd | 1.08 | 2.17 | 3.25 | 4.33 | 3.97 | 4.35 | 7.77 | **9.85** | 9.59 | 9.50 |
| | TCLock | 1.08 | 2.17 | 3.25 | 4.24 | 3.01 | 3.14 | 3.86 | 3.79 | 3.85 | 3.83 |
| | ShflLock | 1.08 | 2.17 | 3.25 | 4.32 | 3.93 | 4.13 | 4.09 | 3.70 | 2.20 | 2.10 |
| | deleg | 0 | 0 | 0 | 0 | 0 | 0 | 98 % | 99 % | 100 % | 100 % |
| spin, list of 4 | Native | 0.90 | 1.63 | 2.42 | **2.47** | 2.54 | 2.57 | 2.63 | 2.52 | 1.72 | 1.61 |
| | kd | 0.90 | 1.63 | 2.39 | 2.70 | 2.65 | 2.60 | 6.55 | 7.33 | **7.69** | 7.33 |
| | TCLock | 0.90 | 1.62 | 2.42 | 2.41 | 2.33 | 2.80 | 3.57 | 3.74 | 3.72 | 3.77 |
| | ShflLock | 0.90 | 1.62 | 2.48 | 2.60 | 2.54 | 2.51 | 2.36 | 2.30 | 1.96 | 1.95 |
| spin, list of 8 | Native | 0.45 | 0.77 | 1.14 | **1.54** | 1.59 | 1.43 | 1.41 | 1.53 | 1.06 | 1.06 |
| | kd | 0.45 | 0.77 | 1.14 | 1.53 | 1.59 | 1.59 | 2.32 | **9.32** | 9.03 | 8.92 |
| | TCLock | 0.45 | 0.76 | 1.13 | 1.50 | 1.64 | 1.92 | 3.52 | 3.55 | 3.50 | 3.66 |
| | ShflLock | 0.45 | 0.77 | 1.16 | 1.54 | 1.53 | 1.53 | 1.40 | 1.50 | 1.29 | 1.28 |
| spin, hash table | Native | 0.90 | 1.66 | 2.43 | **3.15** | 3.06 | 3.32 | 2.80 | 2.61 | 1.59 | 1.49 |
| | kd | 0.90 | 1.66 | 2.43 | 3.15 | 3.08 | 3.06 | 6.76 | **7.05** | 5.91 | 5.86 |
| | TCLock | 0.90 | 1.65 | 2.41 | 3.11 | 2.40 | 2.49 | 4.04 | 3.82 | 3.00 | 2.86 |
| | ShflLock | 0.90 | 1.66 | 2.42 | 3.13 | 3.01 | 3.26 | 2.60 | 2.46 | 1.59 | 1.54 |
| mutex, list of 2 | Native | 1.35 | 2.71 | 4.06 | **4.66** | 3.30 | 3.26 | 3.29 | 3.09 | 1.88 | 1.79 |
| | kd | 1.35 | 2.70 | 4.05 | **5.33** | 3.64 | 3.89 | 4.96 | 4.85 | 4.59 | 4.55 |
| | TCLock | 1.36 | 2.71 | 4.05 | 2.44 | 2.45 | 2.88 | 3.08 | 3.13 | 2.92 | 2.95 |
| mutex, list of 8 | Native | 0.45 | 0.76 | 1.16 | **1.49** | 1.47 | 1.43 | 1.47 | 1.40 | 0.84 | 0.77 |
| | kd | 0.45 | 0.76 | 1.14 | 1.53 | 1.44 | 1.70 | 4.47 | **4.73** | 4.43 | 4.46 |
| | TCLock | 0.45 | 0.76 | 1.15 | 1.50 | 1.45 | 1.85 | 2.60 | 2.96 | 2.80 | 2.77 |
| mutex, hash table | Native | 0.90 | 1.65 | 2.41 | **3.10** | 2.78 | 2.75 | 2.49 | 2.31 | 1.48 | 1.39 |
| | kd | 0.90 | 1.65 | 2.40 | 3.10 | 2.86 | 3.02 | **4.10** | 3.83 | 3.48 | 3.36 |
| | TCLock | 0.90 | 1.65 | 2.41 | 3.08 | 1.99 | 2.36 | 2.84 | 2.83 | 2.27 | 2.24 |
| rwlock, list of 8 | Native | 0.45 | 0.77 | 1.16 | **1.52** | 1.37 | 1.40 | 1.35 | 1.40 | 0.93 | 0.89 |
| | kd | 0.45 | 0.76 | 1.15 | 1.51 | 1.36 | 1.35 | 1.34 | **9.33** | 1.13 | 8.58 |
| | TCLock | 0.45 | 0.76 | 1.15 | 1.50 | 1.48 | 1.78 | 1.99 | 2.05 | 2.03 | 2.02 |
| | deleg | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 100 % | 17 % | 100 % |
| rwsem, list of 8 | Native | 0.68 | 1.07 | **1.55** | 1.48 | 1.45 | 1.41 | 1.57 | 1.48 | 1.09 | 1.01 |
| | kd | 0.68 | 1.07 | 1.53 | 1.36 | 1.50 | 1.92 | **4.74** | 4.73 | 4.62 | 4.62 |
| | TCLock | 0.68 | 1.06 | 1.54 | 1.21 | 1.80 | 2.05 | 2.72 | 2.87 | 2.73 | 2.74 |

Delegated shares of the other profiles: 0 up to 6 workers, 0-96 % at 8,
98-100 % from 16.

* **Native** now scales up to 3-4 workers and then stays flat on one node
  (the queued spinlock hands over at a constant cost) or falls (mutex,
  rwlock: 4.66 -> 3.30 at 6 for the mutex list of 2); across the two nodes
  (48-60) every profile falls to 0.38-0.67 of its peak.
* **kd** runs plain while the queues are short (up to 6-8 workers: the
  entry needs 6 waiters behind the head), within a few percent of Native,
  and delegates from 16: then it keeps rising after Native's peak and stays
  there across the nodes, 2.4-9.6x Native at 60 workers (spin list of 8:
  8.92 against 1.06), 1.5-2.5x TCLock (4.2x on the rwlock list).
* **TCLock** also holds up across nodes (2.0-3.8 Mops/s at 60) but stays
  below kd from 16 workers, and drops below Native at 4-8 workers on the
  mutex profiles (mutex list of 2: 2.44 at 4 against Native's 4.66).
  **ShflLock** follows Native and falls across the nodes as Native does.
* **Open: rwlock writers flap.** The rwlock list of 8 delegates fully at 32
  and 60 (9.33 and 8.58) but not at 16 (0 %) and only 17 % at 48 (1.13):
  the sticky hot-lock rule of kdall43 covers spinlocks and mutexes, not the
  rwlock writers' entry.
