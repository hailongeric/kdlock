// SPDX-License-Identifier: GPL-2.0
/*
 * kd_tc_glue: registers the original TCLock spinlock (tclock_backend's
 * komb_spin_lock/komb_spin_unlock, unchanged) as the third backend of the
 * switchable spinlock objects of a CONFIG_KDLOCK_API kernel
 * (include/kdlock/kd_sw_spin.h, kd_api_tc). Comparison only.
 *
 * Load tclock_backend_km first. Once registered, objects initialised while
 * kd_api_tc has bit 1 set use TCLock for their whole life, so this module
 * takes a reference on itself and cannot be unloaded; through its symbol
 * references it also keeps tclock_backend_km loaded.
 */
#include <linux/module.h>
#include <linux/spinlock.h>

void komb_spin_lock(struct qspinlock *lock);
void komb_spin_unlock(struct qspinlock *lock);

static struct kd_tc_spin_ops kd_tc_glue_ops = {
	.lock	= komb_spin_lock,
	.unlock	= komb_spin_unlock,
};

static int __init kd_tc_glue_init(void)
{
	int ret = kd_tc_spin_register(&kd_tc_glue_ops);

	if (ret)
		return ret;
	__module_get(THIS_MODULE);
	return 0;
}
module_init(kd_tc_glue_init);

MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("TCLock spinlock as a backend of kdlock's switchable lock objects");
