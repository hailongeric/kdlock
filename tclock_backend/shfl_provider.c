// SPDX-License-Identifier: GPL-2.0
/*
 * Benchmark-only build of ShflLock's blocking mutex (AQM), blocking
 * readers-writer semaphore (RWAQM) and non-blocking readers-writer lock
 * (RW-AQS, neutral policy), from the same pinned TCLocks tree as the other
 * ports (upstream/; RCUHT's KERNEL_SYNCSTRESS build: per-CPU AQM queue
 * nodes, so one task per CPU). The RW-AQS wait lock is AQS, whose slow
 * path the TCLock rwsem module exports.
 */
#include <linux/module.h>
#include <linux/percpu.h>

/* Statistics the upstream sources count into (RCUHT defines them). */
DEFINE_PER_CPU(u64, offpath);
DEFINE_PER_CPU(u64, offpath2);
DEFINE_PER_CPU(u64, critpath);
DEFINE_PER_CPU(u64, fpath);
DEFINE_PER_CPU(u64, spath);

static int __init shfl_init(void)
{
	return 0;
}

static void __exit shfl_exit(void)
{
}

module_init(shfl_init);
module_exit(shfl_exit);
MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("ShflLock AQM, RWAQM and RW-AQS for the kdlock benchmark");
