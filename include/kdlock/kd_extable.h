/* SPDX-License-Identifier: GPL-2.0 */
/*
 * Exception-table entries of kdlock's translated copies (kd_image.c).
 * search_exception_tables() asks here after the kernel's, the modules' and
 * BPF's tables (integration/apply_extable.py).
 */
#ifndef _KDLOCK_KD_EXTABLE_H
#define _KDLOCK_KD_EXTABLE_H

struct exception_table_entry;

#ifdef CONFIG_KDLOCK
const struct exception_table_entry *kd_search_extables(unsigned long addr);
#else
static inline const struct exception_table_entry *
kd_search_extables(unsigned long addr)
{
	return NULL;
}
#endif

#endif /* _KDLOCK_KD_EXTABLE_H */
