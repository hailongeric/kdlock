/* SPDX-License-Identifier: GPL-2.0 */
#ifndef KD_BENCH_UAPI_H
#define KD_BENCH_UAPI_H

#include <linux/types.h>
#include <linux/ioctl.h>

#define KDB_MAX_WORKERS	128

enum { KDB_SPIN, KDB_MUTEX, KDB_RWLOCK, KDB_RWSEM,
	/*
	 * Test bodies (correctness of nesting and handback, not workloads):
	 *   NEST_SPIN   write_pct% of operations take spin A then spin B, the
	 *               rest take B alone, so B is contended inside A
	 *   NEST_MUTEX  the same with a mutex as A
	 *   MIX         mutex section that checks `current`, calls through a
	 *               function pointer, and 1/16 each calls yield() or
	 *               takes a second mutex (both leave delegated code)
	 * Every operation counts as a write. mismatches also counts outer
	 * sections whose own counter changed under them, and a final
	 * difference between outer sections run and the outer counter.
	 */
	KDB_NEST_SPIN, KDB_NEST_MUTEX, KDB_MIX,
	/*
	 * `current` inside the section, to measure what task-identity use
	 * costs a delegated section. Same body as SPIN / MUTEX plus
	 *   *_CURR  one read through `current` (current->pid)
	 *   *_CURW  rcu_read_lock()/rcu_read_unlock(), which with preemptible
	 *           RCU write the caller's task structure twice
	 */
	KDB_SPIN_CURR, KDB_SPIN_CURW, KDB_MUTEX_CURR, KDB_MUTEX_CURW,
	/*
	 * Test body, kd only: every operation takes two of four ww mutexes
	 * in random order under one acquire context, backs off on -EDEADLK,
	 * and increments the two counters they protect (run with lines = 2).
	 */
	KDB_WW,
	/*
	 * SPIN through the raw (never delegated) acquire: the plain path
	 * alone. With the native backend: the native queued spinlock code on
	 * the kd lock object.
	 */
	KDB_SPIN_RAW,
	/*
	 * Handback bodies: every sixteenth write section meets something only
	 * its own task may run, so the section is handed back in the middle
	 * and the role exchange is exercised.
	 *   SPIN_HB, RWLOCK_HB  a control-register read (native_read_cr4();
	 *                       copy_from_kernel_nofault() until kdall39)
	 *   RWSEM_HB            yield()
	 */
	KDB_SPIN_HB, KDB_RWLOCK_HB, KDB_RWSEM_HB,
	/*
	 * Spin write sections that each hash a name ending at the last byte of
	 * a vmalloc page: the word load (load_unaligned_zeropad()) reaches the
	 * guard page and is fixed up, in a delegated section through the
	 * image's own exception-table entry. A wrong hash is a mismatch.
	 */
	KDB_SPIN_ZP,
	KDB_NR_FAMILY };
/*
 * KDB_TCLOCK: the original TCLock locks from tclock_backend/ (komb_*),
 * present only in a module built with KDB_TCLOCK=1, for the four base
 * families. Otherwise runs with it fail with EOPNOTSUPP.
 */
/*
 * KDB_SHFL: ShflLock's locks from the same tree, in the same KDB_TCLOCK=1
 * build: the spinlock (AQS), the blocking mutex (AQM), the readers-writer
 * spinlock (RW-AQS) and the blocking readers-writer semaphore (RWAQM).
 */
enum { KDB_NATIVE, KDB_KD, KDB_TCLOCK, KDB_SHFL };

/*
 * One timed run. Layout is mirrored in bench/run_nano.py (RUN_FMT).
 * Workers are kernel threads, each bound to one CPU: worker i to CPU
 * first_cpu + i, or with cpus set to first_cpu + i % cpus, which puts
 * several workers on a CPU (more threads than CPUs).
 */
struct kdb_run {
	/* in */
	__u32 family, backend;
	__u32 lines;		/* padded counters in the protected body: 1 or 16 */
	__u32 write_pct;	/* ignored (100) for spin, mutex and mix */
	__u32 post;		/* register-only rounds after each unlock */
	__u32 workers;
	__u32 first_cpu;
	__u32 ms;
	__u32 cpus;		/* CPUs the workers share; 0: one each */
	/*
	 * KDB_LAYOUT_ARRAY (0): the body increments `lines` counters, each in
	 * a block of its own (1..16). KDB_LAYOUT_LIST (1): it walks a linked
	 * list of `lines` nodes (1..256), each in a block of its own, linked
	 * in a random order over eight times as many blocks, and increments
	 * every node: one dependent load after the other, so on a lock whose
	 * holders change CPU every node is a cache miss of its own.
	 * KDB_LAYOUT_HT (2): rcuht, see below. KDB_LAYOUT_RANGES (3): a
	 * list of byte ranges as a file's lock list, see below.
	 */
	__u32 layout;
	/*
	 * The work between operations: 0 runs `post` rounds after every
	 * operation; 1 draws the number of rounds for each operation uniformly
	 * from [0, 2 * post] (mean `post`), as lock benchmarks with random
	 * non-critical work do, so that the workers do not fall into step.
	 */
	__u32 post_rand;
	/*
	 * 1: time every operation (from the lock call to the return of the
	 * unlock, as its caller sees it) into a histogram that KDB_IOC_HIST
	 * returns after the run. Costs two serialized TSC reads per operation.
	 */
	__u32 lat;
	/* out */
	__u64 elapsed_ns;
	__u64 ops;
	__u64 writes;
	__u64 mismatches;	/* readers that saw unequal counters */
	__u64 sum_delta;	/* counter sum after - before; must equal writes * lines */
	__u64 worker_ops[KDB_MAX_WORKERS];
	__u64 worker_writes[KDB_MAX_WORKERS];
};

#define KDB_IOC_RUN	_IOWR('B', 1, struct kdb_run)

/*
 * Operation latencies of the last run with kdb_run.lat set, all workers
 * together, in TSC cycles. Bucket b < 16 holds b cycles; above, bucket
 * 16 + 16 * (p - 4) + s holds [(16 + s) << (p - 4), (17 + s) << (p - 4))
 * cycles, p = 4 ... (16 buckets per power of two). tsc_khz converts.
 */
#define KDB_HIST_BUCKETS	640
struct kdb_hist {
	__u64 tsc_khz;
	__u64 count[KDB_HIST_BUCKETS];
};
#define KDB_IOC_HIST	_IOR('B', 3, struct kdb_hist)
#define KDB_LAYOUT_ARRAY	0
#define KDB_LAYOUT_LIST		1
/*
 * TCLock's rcuht benchmark, table-lock variant (rs3lab/TCLocks
 * src/kernel/rcuht, rcuhashbash): one lock over a hash table of 1024 buckets
 * and 4096 entries, values in [0, 8192). A write moves the entry of one
 * random value to another random value, a read looks one up, both under the
 * lock. `lines` is ignored; the sum check does not apply (the table is
 * checked instead: 4096 distinct values in range, each in its bucket).
 */
#define KDB_LAYOUT_HT		2
/*
 * A file's lock list, as OFD and POSIX locks keep it under the file's
 * flc_lock: 16 disjoint fixed ranges ordered by offset, each in a block of
 * its own; every worker also has a range of its own, disjoint from all
 * others. All operations take the lock for writing (spin, mutex, rwlock,
 * rwsem). Per iteration i a worker asks whether probe i mod 3 overlaps
 * any range (the first fixed range: found at the first entry; the last
 * one: found after 16 entries; a gap between fixed ranges: no overlap, the
 * whole list is scanned); every eighth iteration it then appends its own
 * range, asks for it (present), removes it and asks again (absent): 10
 * queries, one insertion and one removal per eight iterations, each its
 * own lock acquisition. `post` work follows each iteration. `lines` and
 * `write_pct` are ignored; a query with the wrong answer is a mismatch,
 * and after the run the list must hold exactly the 16 fixed ranges.
 */
#define KDB_LAYOUT_RANGES	3
/*
 * Single-task check of every kd lock API variant: each call must leave the
 * lock state, the interrupt flag and the preempt count as the native
 * variant would. Returns the number of failed checks (details in dmesg).
 */
#define KDB_IOC_APITEST	_IO('B', 2)

#endif
