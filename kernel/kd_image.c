// SPDX-License-Identifier: GPL-2.0
/*
 * kdlock generated-code management.
 *
 * A "site" is the return address of a delegable lock call; the code that
 * follows it is the critical section. The userspace translator builds one
 * image per site: a relocated copy of the section, linked for the address
 * handed out by KD_IOC_IMAGE_ALLOC.
 *
 * Lifetime: a waiter looks its site up with preemption disabled and stays
 * that way until it resumes; the combiner runs images with preemption
 * disabled. So a site or image that has been unpublished is unreachable
 * after one RCU grace period, and publication needs no reference counts.
 *
 * Learning: generated code reports branch targets it does not know. The
 * reports go into a lossy ring that the translator drains; the current
 * invocation never waits for them, it is handed back to its origin.
 *
 * Text lifetime: an image is a copy of kernel or module text and may hold
 * that text's addresses (return addresses, compare chains, rip-relative
 * data). When module text goes away every site is dropped, since any image
 * may contain code copied from it, and kd_text_gen moves on so that an
 * image built from the old text cannot be loaded afterwards.
 */
#include <linux/kernel.h>
#include <linux/slab.h>
#include <linux/hash.h>
#include <linux/rculist.h>
#include <linux/mutex.h>
#include <linux/uaccess.h>
#include <linux/execmem.h>
#include <linux/set_memory.h>
#include <linux/smp.h>
#include <linux/mm.h>
#include <linux/random.h>
#include <asm/current.h>
#include <asm/processor.h>
#include <linux/stackprotector.h>
#include <linux/module.h>
#include <linux/extable.h>
#include <linux/notifier.h>
#include <asm/sections.h>
#include <asm/stackprotector.h>
#include <linux/bitfield.h>
#include <linux/sort.h>
#include <asm/extable.h>
#include <asm/insn.h>
#include <kdlock/kd_extable.h>
#include "kd_internal.h"

#define KD_SITE_BITS		10
#define KD_IMAGE_MAX		(8UL << 20)
#define KD_MISS_BUDGET		64	/* learning reports per published image */
/* Handbacks with a region open are rare and each one matters: report (nearly) all. */
#define KD_RG_BUDGET		(1 << 20)
#define KD_SITE_WINDOW		256	/* executions between usefulness checks */
#define KD_REQ_BITS		10
#define KD_REQ_THRESHOLD	64	/* contended waits before a site is requested */
#define KD_REQ_REPEAT		4096	/* ... and again every this many (power of two) */
#define KD_RING_SIZE		4096	/* power of two */

struct kd_image {
	struct list_head link;
	void		*text;
	size_t		size;
	u32		id;
	bool		loaded;
	bool		ex_listed;	/* on kd_ex_images */
	u32		ex_count;
	/* The image's exception table, in its tail past the code. */
	const struct exception_table_entry *ex;
	/* The entries' restart twins, same order; ->data 0: none (kd_image_extable()). */
	const struct exception_table_entry *ex_rs;
	struct list_head ex_link;
};

static struct hlist_head kd_sites[1 << KD_SITE_BITS];
static LIST_HEAD(kd_images);		/* allocated, not yet attached to a site */
static DEFINE_MUTEX(kd_image_mutex);	/* serialises all publication */
static u32 kd_next_id = 1;
static u32 kd_text_gen = 1;		/* under kd_image_mutex */

extern struct exception_table_entry __start___ex_table[], __stop___ex_table[];

/* Loaded images with exception-table entries; kd_search_extables() walks it. */
static LIST_HEAD(kd_ex_images);
static DEFINE_SPINLOCK(kd_ex_lock);
/* At most this many exception-table entries per image. */
#define KD_EX_MAX		4096

/* ---- site lookup (waiter side, any context, preemption off) ----------------- */

struct kd_site *kd_site_find(unsigned long rip)
{
	struct kd_site *s;

	hlist_for_each_entry_rcu(s, &kd_sites[hash_long(rip, KD_SITE_BITS)], hash,
				 true) {
		if (s->rip == rip)
			return s;
	}
	return NULL;
}

/*
 * Count contended waits at sites without an image and ask the translator
 * for the hot ones. Direct-mapped and unsynchronised on purpose: this runs
 * inside arbitrary lock slow paths, so it must not allocate or lock, and a
 * lost or duplicated request only delays or repeats a compile. The request
 * repeats while the site stays without an image, so a request lost in the
 * event ring (or sent while no translator ran) is not final.
 */
static struct {
	unsigned long	rip;
	u32		count;
} kd_req[1 << KD_REQ_BITS];

void kd_site_request(unsigned long rip)
{
	typeof(&kd_req[0]) e = &kd_req[hash_long(rip, KD_REQ_BITS)];
	u32 n;

	if (READ_ONCE(e->rip) != rip) {
		WRITE_ONCE(e->rip, rip);
		WRITE_ONCE(e->count, 0);
	}
	n = READ_ONCE(e->count) + 1;
	WRITE_ONCE(e->count, n);
	if ((n & (KD_REQ_REPEAT - 1)) == KD_REQ_THRESHOLD)
		kd_event_push(KD_EV_REQUEST, rip, rip, 0);
}

/*
 * Serialises the changes of ->entry that must not interleave: loading and
 * removing an image against switching a site on again (kd_site_retry()).
 */
static DEFINE_RAW_SPINLOCK(kd_site_switch);

#define KD_SITE_RETRY_MAX	2	/* longest wait: HZ << 2 */

/*
 * A switched-off site is tried again after a while: what it executes may
 * have changed. mmap and munmap were switched off by a test that unmaps
 * touched memory (most sections end at a frontier there) and then stayed
 * off for a workload they would have served completely. The wait doubles
 * with every switch-off in a row, from 1 s to 4 s, so a site that stays
 * bad costs one window of handed-back sections per wait. (It went up to
 * 64 s until 2026-11-20. Since then a munmap of mapped pages switches its
 * site off as well (kd_exec_one(), kept downgrade), the same site serves
 * one process after another, and a window of 256 sections every 4 s is
 * nothing against the minute a workload that completes would wait.)
 *
 * Called by a contended caller that found the site off; preemption is
 * off. Whoever gets the lock decides; the others go on without.
 */
void kd_site_retry(struct kd_site *site)
{
	unsigned long flags;
	void *e;

	if (!READ_ONCE(site->entry_saved) ||
	    time_before(jiffies, READ_ONCE(site->retry_at)))
		return;
	if (!raw_spin_trylock_irqsave(&kd_site_switch, flags))
		return;
	e = READ_ONCE(site->entry_saved);
	if (e && !READ_ONCE(site->entry) &&
	    !time_before(jiffies, READ_ONCE(site->retry_at))) {
		WRITE_ONCE(site->ok, 0);
		WRITE_ONCE(site->bad, 0);
		/*
		 * A trial may report again. The reports of an image are
		 * bounded (KD_MISS_BUDGET), and they can be lost: the event
		 * ring is lossy and a daemon that is busy building does not
		 * read it. An image whose budget went that way missed at
		 * every section from then on with nobody told (the mmap lock
		 * sites in lkp-macro-20261119, section 6.5). One budget per
		 * trial keeps the volume bounded, at most KD_MISS_BUDGET
		 * reports per site and second.
		 */
		atomic_set(&site->miss_budget, KD_MISS_BUDGET);
		smp_store_release(&site->entry, e);
		kd_stat_cpu_inc(KD_STAT_SITE_RETRY);
	}
	raw_spin_unlock_irqrestore(&kd_site_switch, flags);
}

/*
 * Combiner-side accounting. A site of whose sections more than
 * kd_site_bad_pct percent are handed back costs more than it saves, so it
 * is switched off until the translator publishes a better image or the
 * retry time has passed. Counters are approximate by design.
 *
 * The share was "more than half" until 2026-11-20. A handed-back section
 * costs more than a completed one saves: the combiner has run part of it,
 * the origin has to be resumed and runs the rest alone. What was measured
 * with the daemon against the same kernel without it (lkp-macro-20261119,
 * 64 workers): 13% handed back (stress-ng fcntl) 1.07; 18-22% (will-it-scale
 * pread2 and readseek2 in processes) 0.35-0.50; 28% (stress-ng chattr) 0.85;
 * 46% (upstream will-it-scale brk1, whose shrinking half ends at the TLB
 * flush) 0.79, with the site left on by the old rule.
 */
static unsigned int kd_site_bad_pct __read_mostly = 15;
core_param(kd_site_bad_pct, kd_site_bad_pct, uint, 0644);

void kd_site_account(struct kd_site *site, bool done)
{
	u32 ok, bad;
	bool off;

	if (done)
		WRITE_ONCE(site->ok, site->ok + 1);
	else
		WRITE_ONCE(site->bad, site->bad + 1);
	ok = READ_ONCE(site->ok);
	bad = READ_ONCE(site->bad);
	if (ok + bad < KD_SITE_WINDOW)
		return;
	WRITE_ONCE(site->ok, 0);
	WRITE_ONCE(site->bad, 0);
	off = bad * 100 > (ok + bad) * READ_ONCE(kd_site_bad_pct);
	if (off && READ_ONCE(site->entry)) {
		u32 offs = READ_ONCE(site->offs);

		WRITE_ONCE(site->retry_at, jiffies + (HZ << offs));
		if (offs < KD_SITE_RETRY_MAX)
			WRITE_ONCE(site->offs, offs + 1);
		WRITE_ONCE(site->entry, NULL);
		kd_event_push(KD_EV_SITE_OFF, site->rip, site->rip, bad);
	} else if (!off && READ_ONCE(site->offs)) {
		WRITE_ONCE(site->offs, 0);
	}
}

/* ---- event ring ------------------------------------------------------------- */

struct kd_ring_slot {
	atomic_long_t	seq;		/* index + 1 once the slot is complete */
	struct kd_event	ev;
};

static struct kd_ring_slot kd_ring[KD_RING_SIZE];
static atomic_long_t kd_ring_head;
static unsigned long kd_ring_tail;	/* reader only, under kd_image_mutex */

/* Any context. Overwrites the oldest entries when the reader is slow. */
void kd_event_push(u32 type, unsigned long site, unsigned long ip, unsigned long target)
{
	unsigned long idx = atomic_long_fetch_inc(&kd_ring_head);
	struct kd_ring_slot *s = &kd_ring[idx & (KD_RING_SIZE - 1)];

	atomic_long_set(&s->seq, 0);
	s->ev.type = type;
	s->ev.cpu = raw_smp_processor_id();
	s->ev.site = site;
	s->ev.ip = ip;
	s->ev.target = target;
	atomic_long_set_release(&s->seq, idx + 1);
}

ssize_t kd_event_read(char __user *buf, size_t len)
{
	unsigned long head;
	ssize_t done = 0;

	mutex_lock(&kd_image_mutex);
	head = atomic_long_read(&kd_ring_head);
	if (head - kd_ring_tail > KD_RING_SIZE)
		kd_ring_tail = head - KD_RING_SIZE;

	while (kd_ring_tail != head && len - done >= sizeof(struct kd_event)) {
		struct kd_ring_slot *s = &kd_ring[kd_ring_tail & (KD_RING_SIZE - 1)];
		struct kd_event ev;

		/* Copy between two matching sequence reads, or skip the slot. */
		if (atomic_long_read_acquire(&s->seq) == kd_ring_tail + 1) {
			ev = s->ev;
			if (atomic_long_read(&s->seq) == kd_ring_tail + 1) {
				if (copy_to_user(buf + done, &ev, sizeof(ev))) {
					done = done ? done : -EFAULT;
					break;
				}
				done += sizeof(ev);
			}
		}
		kd_ring_tail++;
	}
	mutex_unlock(&kd_image_mutex);
	return done;
}

/* ---- images ----------------------------------------------------------------- */

/* ---- exception-table entries of images ---------------------------------------- */

/* The kernel's or a module's entry for an instruction, not an image's. */
static const struct exception_table_entry *kd_orig_extable(unsigned long addr)
{
	const struct exception_table_entry *e;

	e = search_kernel_exception_table(addr);
	if (!e)
		e = search_module_extables(addr);
	return e;
}

static unsigned long kd_ex_fixup(const struct exception_table_entry *e)
{
	return (unsigned long)&e->fixup + e->fixup;
}

/*
 * Whether a copy may carry this entry: its handler must give the same
 * result on any CPU and for any task, and the instruction must mean the
 * same on the executor.
 *
 * EX_TYPE_ZEROPAD (load_unaligned_zeropad(): a word load from kernel
 * memory that zero-fills the bytes past the end of a mapping; name hashing
 * and comparison in the dcache and path walk).
 *
 * With SMAP, the user-access types: EX_TYPE_UACCESS (user loads and stores,
 * also copy_from_kernel_nofault() on kernel addresses), EX_TYPE_UCOPY_LEN
 * (copy loops) and EX_TYPE_IMM_REG (futex word atomics, -EFAULT into a
 * register). Their handlers only set registers and the resume address. A
 * user access needs AC, so in the copy it follows the copy's own stac,
 * and the translator guards every stac (kd_user_bits(): the executor runs
 * the origin's address space and protection keys, and a fault would not be
 * handled natively either). The translator keeps segment-register and
 * FPU instructions, which also carry EX_TYPE_IMM_REG entries, as
 * frontiers. The other types are on instructions that work on the CPU or
 * the task (MSRs, shadow stack, MCE-safe copies).
 */
static bool kd_ex_allowed(const struct exception_table_entry *e)
{
	switch (FIELD_GET(EX_DATA_TYPE_MASK, e->data)) {
	case EX_TYPE_ZEROPAD:
		return true;
	case EX_TYPE_UACCESS:
	case EX_TYPE_UCOPY_LEN:
	case EX_TYPE_IMM_REG:
		return cpu_feature_enabled(X86_FEATURE_SMAP);
	}
	return false;
}

/*
 * search_exception_tables() after the kernel's, the modules' and BPF's
 * tables. Only an image's own code faults at an address inside it, and an
 * image is freed only after no executor can be running it, so the entry
 * stays valid while its fault is fixed up. Other faults do not reach here
 * unless no other table has their address (the oops path), and then pay
 * for one walk of a short list.
 */
const struct exception_table_entry *kd_search_extables(unsigned long addr)
{
	const struct exception_table_entry *e = NULL;
	struct kd_image *img;

	rcu_read_lock();
	list_for_each_entry_rcu(img, &kd_ex_images, ex_link) {
		if (addr - (unsigned long)img->text < img->size) {
			e = search_extable(img->ex, img->ex_count, addr);
			/*
			 * A user access whose fault the native kernel would
			 * handle: not the fixup (the access has not failed),
			 * the restart stub, which hands the section back at
			 * this instruction. The twin entry is a plain jump
			 * (EX_TYPE_DEFAULT): the registers stay as the fault
			 * left them, for the origin to run it again.
			 */
			if (e && img->ex_rs && img->ex_rs[e - img->ex].data &&
			    kd_user_fault_restarts()) {
				e = &img->ex_rs[e - img->ex];
				kd_stat_cpu_inc(KD_STAT_USER_RESTART);
			}
			break;
		}
	}
	rcu_read_unlock();
	if (e)
		kd_stat_cpu_inc(KD_STAT_IMG_FIXUP);
	return e;
}

static int kd_ex_cmp(const void *a, const void *b)
{
	const struct kd_ex_entry *x = a, *y = b;

	return x->insn_off < y->insn_off ? -1 : x->insn_off > y->insn_off;
}

/*
 * Write the image's exception table into its tail past the code, so that
 * the entries' 32-bit self-relative offsets reach the copied instructions
 * (as BPF places a program's table in its image), and behind it the table
 * of restart twins: for an entry with a restart stub (a user-access type
 * only), the same instruction with a plain jump to the stub
 * (kd_search_extables() says when it is used). Called before the image
 * becomes read-only. Each entry names an original instruction with an
 * allowed entry, and the copy must be that instruction byte for byte. For
 * EX_TYPE_ZEROPAD the fixup must follow it, as in the original:
 * ex_handler_zeropad() decodes the faulting instruction and continues at
 * the next one. The other fixups land where the translator put the copy of
 * the original fixup target (or an exit to it).
 */
static int kd_image_extable(struct kd_image *img, const struct kd_image_load *l)
{
	struct exception_table_entry *t, *rs;
	struct kd_ex_entry *x;
	unsigned long toff;
	u32 i, n = l->ex_count;
	int ret = 0;

	if (!n)
		return 0;
	toff = ALIGN(l->len, sizeof(u64));
	if (n > KD_EX_MAX || toff + (u64)2 * n * sizeof(*t) > img->size)
		return -EINVAL;
	x = kvmalloc_array(n, sizeof(*x), GFP_KERNEL);
	if (!x)
		return -ENOMEM;
	if (copy_from_user(x, u64_to_user_ptr(l->ex_buf), n * sizeof(*x))) {
		ret = -EFAULT;
		goto out;
	}
	sort(x, n, sizeof(*x), kd_ex_cmp, NULL);
	t = img->text + toff;
	rs = t + n;
	for (i = 0; i < n; i++) {
		/* Text is live: kd_image_mutex is held and the generation matched. */
		const struct exception_table_entry *e = kd_orig_extable(x[i].orig);
		struct insn insn;
		u64 len;

		if (!e || !kd_ex_allowed(e) ||
		    (i && x[i].insn_off == x[i - 1].insn_off) ||
		    x[i].insn_off >= l->len || x[i].fixup_off >= l->len ||
		    insn_decode_kernel(&insn, (void *)x[i].orig)) {
			ret = -EINVAL;
			goto out;
		}
		len = insn.length;
		if (x[i].insn_off + len > l->len ||
		    memcmp(img->text + x[i].insn_off, (void *)x[i].orig, len) ||
		    (FIELD_GET(EX_DATA_TYPE_MASK, e->data) == EX_TYPE_ZEROPAD &&
		     (kd_ex_fixup(e) != x[i].orig + len ||
		      x[i].fixup_off != x[i].insn_off + len))) {
			ret = -EINVAL;
			goto out;
		}
		t[i].insn = (long)(img->text + x[i].insn_off) - (long)&t[i].insn;
		t[i].fixup = (long)(img->text + x[i].fixup_off) - (long)&t[i].fixup;
		t[i].data = e->data;
		rs[i].insn = (long)(img->text + x[i].insn_off) - (long)&rs[i].insn;
		rs[i].fixup = 0;
		rs[i].data = 0;
		if (x[i].restart_off) {
			/* Only where running the instruction again is the native outcome. */
			if (FIELD_GET(EX_DATA_TYPE_MASK, e->data) == EX_TYPE_ZEROPAD ||
			    x[i].restart_off >= l->len) {
				ret = -EINVAL;
				goto out;
			}
			rs[i].fixup = (long)(img->text + x[i].restart_off) - (long)&rs[i].fixup;
			rs[i].data = EX_TYPE_DEFAULT;
		}
	}
	img->ex = t;
	img->ex_rs = rs;
	img->ex_count = n;
out:
	kvfree(x);
	return ret;
}

/* Take the image off kd_ex_images; the caller waits for a grace period. */
static bool kd_image_unlist(struct kd_image *img)
{
	if (!img || !img->ex_listed)
		return false;
	spin_lock(&kd_ex_lock);
	list_del_rcu(&img->ex_link);
	spin_unlock(&kd_ex_lock);
	img->ex_listed = false;
	return true;
}

/* No executor may be running the image any more (a grace period passed). */
static void kd_image_free(struct kd_image *img)
{
	if (!img)
		return;
	/* A search may still be walking past it. */
	if (kd_image_unlist(img))
		synchronize_rcu();
	execmem_free(img->text);
	kfree(img);
}

/*
 * Reserve executable address space so the translator can link the image
 * for its final address. The memory stays writable until it is loaded.
 *
 * EXECMEM_BPF is used because, like a BPF program, an image is written
 * once while still RW and then switched to ROX; it also places the image
 * within rel32 range of kernel text, which the generated code relies on.
 */
static long kd_image_alloc(struct kd_image_alloc __user *uarg)
{
	struct kd_image_alloc a;
	struct kd_image *img;

	if (copy_from_user(&a, uarg, sizeof(a)))
		return -EFAULT;
	if (!a.size || a.size > KD_IMAGE_MAX)
		return -EINVAL;

	img = kzalloc(sizeof(*img), GFP_KERNEL);
	if (!img)
		return -ENOMEM;
	img->size = PAGE_ALIGN(a.size);
	img->text = execmem_alloc(EXECMEM_BPF, img->size);
	if (!img->text) {
		kfree(img);
		return -ENOMEM;
	}

	mutex_lock(&kd_image_mutex);
	img->id = kd_next_id++;
	list_add(&img->link, &kd_images);
	mutex_unlock(&kd_image_mutex);

	a.base = (unsigned long)img->text;
	a.id = img->id;
	if (copy_to_user(uarg, &a, sizeof(a)))
		return -EFAULT;	/* the image stays listed and is reaped on reuse */
	return 0;
}

/*
 * Text region holding addr: core kernel text, or the text (or init text)
 * of a module that is not going away. Called under kd_image_mutex: the
 * module notifier needs that mutex before the module's memory is freed,
 * so a module seen live here stays mapped until the mutex is released.
 */
static bool kd_text_region(unsigned long addr, unsigned long *start,
			   unsigned long *end, struct module **modp)
{
	static const enum mod_mem_type types[] = { MOD_TEXT, MOD_INIT_TEXT };
	struct module *mod;
	unsigned int i;

	lockdep_assert_held(&kd_image_mutex);
	*modp = NULL;
	if (__is_kernel_text(addr)) {
		*start = (unsigned long)_stext;
		*end = (unsigned long)_etext;
		return true;
	}
	guard(rcu)();
	mod = __module_text_address(addr);
	if (!mod || !module_is_live(mod))
		return false;
	for (i = 0; i < ARRAY_SIZE(types); i++) {
		struct module_memory *m = &mod->mem[types[i]];
		unsigned long b = (unsigned long)m->base;

		/* Init text is freed once the module is live. */
		if (types[i] == MOD_INIT_TEXT && mod->state != MODULE_STATE_COMING)
			continue;

		if (m->size && addr >= b && addr < b + m->size) {
			*start = b;
			*end = b + m->size;
			*modp = mod;
			return true;
		}
	}
	return false;
}

/*
 * Fill a reserved image and publish it for its site. The entry pointer is
 * the single publication point: waiters either see the old complete image
 * or the new complete image. The old one is freed after a grace period,
 * when no waiter that looked it up can still be queued or executing.
 *
 * The image is refused when text changed since the translator read it
 * (-ESTALE) or when the site is not in live text. A refused or failed
 * image is freed here; the translator allocates a new one to retry.
 */
static long kd_image_load(struct kd_image_load __user *uarg)
{
	struct kd_image_load l;
	struct kd_image *img = NULL, *it, *old = NULL;
	struct kd_site *site;
	unsigned long flags;
	unsigned long start, end;
	struct module *mod;
	long ret = 0;

	if (copy_from_user(&l, uarg, sizeof(l)))
		return -EFAULT;

	mutex_lock(&kd_image_mutex);
	list_for_each_entry(it, &kd_images, link) {
		if (it->id == l.id) {
			img = it;
			break;
		}
	}
	if (!img) {
		ret = -EINVAL;
		goto out;
	}
	/* From here on the image belongs to this call. */
	list_del(&img->link);
	if (l.len > img->size || l.entry_off >= l.len) {
		ret = -EINVAL;
		goto out;
	}
	if (l.gen != kd_text_gen) {
		ret = -ESTALE;
		goto out;
	}
	if (!kd_text_region(l.site, &start, &end, &mod)) {
		ret = -ENOENT;
		goto out;
	}
	if (copy_from_user(img->text, u64_to_user_ptr(l.buf), l.len)) {
		ret = -EFAULT;
		goto out;
	}
	/* Pad with int3 so a stray jump stops immediately. */
	memset(img->text + l.len, 0xcc, img->size - l.len);
	ret = kd_image_extable(img, &l);
	if (ret)
		goto out;
	ret = set_memory_rox((unsigned long)img->text, img->size >> PAGE_SHIFT);
	if (ret)
		goto out;
	img->loaded = true;
	/* Searchable before the image is published. */
	if (img->ex_count) {
		spin_lock(&kd_ex_lock);
		list_add_tail_rcu(&img->ex_link, &kd_ex_images);
		img->ex_listed = true;
		spin_unlock(&kd_ex_lock);
	}

	site = kd_site_find(l.site);
	if (!site) {
		/* A power-of-two size, so the slab aligns it to its cache lines. */
		BUILD_BUG_ON(sizeof(*site) != 2 * SMP_CACHE_BYTES);
		site = kzalloc(sizeof(*site), GFP_KERNEL);
		if (!site) {
			ret = -ENOMEM;
			goto out;
		}
		site->rip = l.site;
		hlist_add_head_rcu(&site->hash,
				   &kd_sites[hash_long(l.site, KD_SITE_BITS)]);
	}
	old = site->img;
	site->img = img;
	img = NULL;
	WRITE_ONCE(site->ok, 0);
	WRITE_ONCE(site->bad, 0);
	/* With the image; see kd_user_bits() for a waiter of the old one. */
	WRITE_ONCE(site->user, !!(l.flags & KD_LOAD_USER));
	atomic_set(&site->miss_budget, KD_MISS_BUDGET);
	atomic_set(&site->hb_budget, 256);
	atomic_set(&site->rg_budget, KD_RG_BUDGET);
	raw_spin_lock_irqsave(&kd_site_switch, flags);
	WRITE_ONCE(site->entry_saved, site->img->text + l.entry_off);
	WRITE_ONCE(site->offs, 0);
	smp_store_release(&site->entry, site->img->text + l.entry_off);
	raw_spin_unlock_irqrestore(&kd_site_switch, flags);
out:
	mutex_unlock(&kd_image_mutex);
	/* Never published: nobody can be running it. */
	kd_image_free(img);
	if (old) {
		synchronize_rcu();
		kd_image_free(old);
	}
	return ret;
}

/*
 * Text [start, end) is about to go away. Unpublish every image, wait until
 * no waiter can still be queued on or executing one, free them all, and
 * tell the translator. Requests restart from zero so busy sites ask again.
 */
static void kd_text_gone(unsigned long start, unsigned long end)
{
	struct kd_site *s;
	struct hlist_node *tmp;
	unsigned long flags;
	unsigned int b;
	bool any;
	u32 gen;

	mutex_lock(&kd_image_mutex);
	gen = ++kd_text_gen;
	raw_spin_lock_irqsave(&kd_site_switch, flags);
	for (b = 0; b < ARRAY_SIZE(kd_sites); b++)
		hlist_for_each_entry(s, &kd_sites[b], hash) {
			WRITE_ONCE(s->entry_saved, NULL);
			WRITE_ONCE(s->entry, NULL);
		}
	raw_spin_unlock_irqrestore(&kd_site_switch, flags);
	/* Waiters hold preemption off from lookup until they resume. */
	synchronize_rcu();
	/* One more grace period for all exception-table searches, not one each. */
	for (b = 0, any = false; b < ARRAY_SIZE(kd_sites); b++)
		hlist_for_each_entry(s, &kd_sites[b], hash)
			any |= kd_image_unlist(s->img);
	if (any)
		synchronize_rcu();
	for (b = 0; b < ARRAY_SIZE(kd_sites); b++) {
		hlist_for_each_entry_safe(s, tmp, &kd_sites[b], hash) {
			hlist_del_rcu(&s->hash);
			kd_image_free(s->img);
			kfree_rcu(s, rcu);
		}
	}
	memset(kd_req, 0, sizeof(kd_req));
	kd_event_push(KD_EV_TEXT_GONE, start, end, gen);
	mutex_unlock(&kd_image_mutex);
}

static int kd_module_notify(struct notifier_block *nb, unsigned long action,
			    void *data)
{
	struct module *mod = data;
	struct module_memory *m;

	switch (action) {
	case MODULE_STATE_COMING:
		/* New text and symbols: the translator must reread them. */
		mutex_lock(&kd_image_mutex);
		kd_text_gen++;
		mutex_unlock(&kd_image_mutex);
		break;
	case MODULE_STATE_LIVE:
		/* Init text is freed after this notification. */
		m = &mod->mem[MOD_INIT_TEXT];
		if (m->size)
			kd_text_gone((unsigned long)m->base,
				     (unsigned long)m->base + m->size);
		break;
	case MODULE_STATE_GOING:
		m = &mod->mem[MOD_TEXT];
		kd_text_gone((unsigned long)m->base, (unsigned long)m->base + m->size);
		break;
	}
	return NOTIFY_OK;
}

static struct notifier_block kd_module_nb = {
	.notifier_call = kd_module_notify,
};

static int __init kd_image_init(void)
{
	return register_module_notifier(&kd_module_nb);
}
device_initcall(kd_image_init);

static long kd_site_drop(struct kd_site_ctl __user *uarg)
{
	struct kd_site_ctl c;
	struct kd_site *site;
	struct kd_image *img = NULL;

	if (copy_from_user(&c, uarg, sizeof(c)))
		return -EFAULT;

	mutex_lock(&kd_image_mutex);
	site = kd_site_find(c.site);
	if (site) {
		unsigned long flags;

		raw_spin_lock_irqsave(&kd_site_switch, flags);
		WRITE_ONCE(site->entry_saved, NULL);
		WRITE_ONCE(site->entry, NULL);
		raw_spin_unlock_irqrestore(&kd_site_switch, flags);
		hlist_del_rcu(&site->hash);
		img = site->img;
	}
	mutex_unlock(&kd_image_mutex);
	if (!site)
		return -ENOENT;
	synchronize_rcu();
	kd_image_free(img);
	kfree(site);
	return 0;
}

/* ---- translator support ----------------------------------------------------- */

static long kd_read_kernel(struct kd_read_req __user *uarg)
{
	struct kd_read_req r;
	u8 chunk[256];
	u64 off = 0;

	if (copy_from_user(&r, uarg, sizeof(r)))
		return -EFAULT;
	if (r.len > (1 << 20))
		return -EINVAL;
	while (off < r.len) {
		size_t n = min_t(u64, sizeof(chunk), r.len - off);

		if (copy_from_kernel_nofault(chunk, (void *)(unsigned long)(r.addr + off), n))
			return -EFAULT;
		if (copy_to_user(u64_to_user_ptr(r.buf + off), chunk, n))
			return -EFAULT;
		off += n;
	}
	return 0;
}

/*
 * Report the text region holding q.addr and the instructions in it that
 * have exception-table entries (see struct kd_text_query).
 */
static long kd_text_query(struct kd_text_query __user *uarg)
{
	const struct exception_table_entry *ex = NULL;
	struct kd_text_query q;
	unsigned long start = 0, end = 0;
	struct module *mod;
	unsigned int i, num = 0;
	u64 __user *out;
	long ret = 0;

	if (copy_from_user(&q, uarg, sizeof(q)))
		return -EFAULT;
	out = u64_to_user_ptr(q.buf);
	q.count = 0;

	mutex_lock(&kd_image_mutex);
	q.gen = kd_text_gen;
	if (q.addr && kd_text_region(q.addr, &start, &end, &mod)) {
		if (mod) {
			ex = mod->extable;
			num = mod->num_exentries;
		} else {
			ex = __start___ex_table;
			num = __stop___ex_table - __start___ex_table;
		}
	}
	for (i = 0; i < num; i++) {
		unsigned long insn = (unsigned long)&ex[i].insn + ex[i].insn;

		if (insn < start || insn >= end)
			continue;
		if (q.count < q.max && put_user(insn, out + q.count)) {
			ret = -EFAULT;
			break;
		}
		q.count++;
	}
	mutex_unlock(&kd_image_mutex);
	q.start = start;
	q.end = end;
	if (!ret && copy_to_user(uarg, &q, sizeof(q)))
		ret = -EFAULT;
	return ret;
}

#define KD_PCPU(field)	((unsigned long)&kd_cpu + offsetof(struct kd_cpu, field))

#define KD_SYM(fn, c, o) \
	{ .addr = (unsigned long)(fn), .cls = (c), .op = (o) }
#define KD_SYM_NEST(fn, o) \
	{ .addr = (unsigned long)(fn), .alt = (unsigned long)(fn##_jit), \
	  .cls = KD_SYM_NESTED, .op = (o) }

/*
 * The kd_ functions generated code may meet, by class (kd_uapi.h).
 * Spin-class acquires are called through their _jit entry, which leaves
 * generated code only when contended. KD_SYM_LOCAL functions never sleep
 * and act for the origin through kd_logical_current(), so the copy calls
 * them natively. A kd_ function that is not listed here is a frontier.
 */
static const struct kd_sym kd_syms[] = {
	KD_SYM(kd_spin_unlock,			KD_SYM_UNLOCK,	KD_OP_UNLOCK),
	KD_SYM(kd_spin_unlock_irq,		KD_SYM_UNLOCK,	KD_OP_UNLOCK_IRQ),
	KD_SYM(kd_spin_unlock_irqrestore,	KD_SYM_UNLOCK,	KD_OP_UNLOCK_IRQRESTORE),
	KD_SYM(kd_spin_unlock_bh,		KD_SYM_UNLOCK,	KD_OP_UNLOCK_BH),
	KD_SYM(kd_write_unlock,			KD_SYM_UNLOCK,	KD_OP_UNLOCK),
	KD_SYM(kd_write_unlock_irq,		KD_SYM_UNLOCK,	KD_OP_UNLOCK_IRQ),
	KD_SYM(kd_write_unlock_irqrestore,	KD_SYM_UNLOCK,	KD_OP_UNLOCK_IRQRESTORE),
	KD_SYM(kd_write_unlock_bh,		KD_SYM_UNLOCK,	KD_OP_UNLOCK_BH),
	KD_SYM(kd_mutex_unlock,			KD_SYM_UNLOCK,	KD_OP_UNLOCK_SLEEPABLE),
	KD_SYM(kd_up_write,			KD_SYM_UNLOCK,	KD_OP_UNLOCK_SLEEPABLE),
	KD_SYM(kd_downgrade_write,		KD_SYM_UNLOCK,	KD_OP_DOWNGRADE),
	KD_SYM(kd_up_read,			KD_SYM_UNLOCK,	KD_OP_UP_READ),
	KD_SYM(kd_mutex_lock,			KD_SYM_ACQUIRE,	KD_OP_MUTEX_LOCK),
	KD_SYM(kd_mutex_lock_interruptible,	KD_SYM_ACQUIRE,	KD_OP_MUTEX_LOCK),
	KD_SYM(kd_mutex_lock_killable,		KD_SYM_ACQUIRE,	KD_OP_MUTEX_LOCK),
	KD_SYM(kd_mutex_lock_io,		KD_SYM_ACQUIRE,	KD_OP_MUTEX_LOCK),
	KD_SYM(kd_down_read,			KD_SYM_ACQUIRE,	KD_OP_DOWN_READ),
	KD_SYM(kd_down_read_interruptible,	KD_SYM_ACQUIRE,	KD_OP_DOWN_READ),
	KD_SYM(kd_down_read_killable,		KD_SYM_ACQUIRE,	KD_OP_DOWN_READ),
	KD_SYM(kd_down_write,			KD_SYM_ACQUIRE,	KD_OP_DOWN_WRITE),
	KD_SYM(kd_down_write_killable,		KD_SYM_ACQUIRE,	KD_OP_DOWN_WRITE),
	KD_SYM_NEST(kd_spin_lock,		KD_OP_NEST_SPIN),
	KD_SYM_NEST(kd_spin_lock_irq,		KD_OP_NEST_SPIN),
	KD_SYM_NEST(kd_spin_lock_irqsave,	KD_OP_NEST_SPIN),
	KD_SYM_NEST(kd_spin_lock_bh,		KD_OP_NEST_SPIN),
	KD_SYM_NEST(kd_write_lock,		KD_OP_NEST_WRITE),
	KD_SYM_NEST(kd_write_lock_irq,		KD_OP_NEST_WRITE),
	KD_SYM_NEST(kd_write_lock_irqsave,	KD_OP_NEST_WRITE),
	KD_SYM_NEST(kd_write_lock_bh,		KD_OP_NEST_WRITE),
	/* Spin without publishing, or do not wait at all. */
	KD_SYM(kd_raw_spin_lock,		KD_SYM_LOCAL,	0),
	KD_SYM(kd_raw_spin_lock_irq,		KD_SYM_LOCAL,	0),
	KD_SYM(kd_raw_spin_lock_irqsave,	KD_SYM_LOCAL,	0),
	KD_SYM(kd_raw_spin_lock_bh,		KD_SYM_LOCAL,	0),
	KD_SYM(kd_arch_spin_lock,		KD_SYM_LOCAL,	0),
	KD_SYM(kd_spin_trylock,			KD_SYM_LOCAL,	0),
	KD_SYM(kd_spin_trylock_bh,		KD_SYM_LOCAL,	0),
	KD_SYM(kd_spin_trylock_irq,		KD_SYM_LOCAL,	0),
	KD_SYM(kd_spin_trylock_irqsave,		KD_SYM_LOCAL,	0),
	KD_SYM(kd_write_trylock,		KD_SYM_LOCAL,	0),
	KD_SYM(kd_write_trylock_irqsave,	KD_SYM_LOCAL,	0),
	KD_SYM(kd_arch_write_lock,		KD_SYM_LOCAL,	0),
	KD_SYM(kd_read_lock,			KD_SYM_LOCAL,	0),
	KD_SYM(kd_read_lock_irq,		KD_SYM_LOCAL,	0),
	KD_SYM(kd_read_lock_irqsave,		KD_SYM_LOCAL,	0),
	KD_SYM(kd_read_lock_bh,			KD_SYM_LOCAL,	0),
	KD_SYM(kd_arch_read_lock,		KD_SYM_LOCAL,	0),
	KD_SYM(kd_read_trylock,			KD_SYM_LOCAL,	0),
	KD_SYM(kd_read_unlock,			KD_SYM_LOCAL,	0),
	KD_SYM(kd_read_unlock_irq,		KD_SYM_LOCAL,	0),
	KD_SYM(kd_read_unlock_irqrestore,	KD_SYM_LOCAL,	0),
	KD_SYM(kd_read_unlock_bh,		KD_SYM_LOCAL,	0),
	KD_SYM(kd_mutex_trylock,		KD_SYM_LOCAL,	0),
	KD_SYM(kd_mutex_get_owner,		KD_SYM_LOCAL,	0),
	KD_SYM(kd_ww_mutex_trylock,		KD_SYM_LOCAL,	0),
	KD_SYM(kd_ww_mutex_unlock,		KD_SYM_LOCAL,	0),
	KD_SYM(kd_down_read_trylock,		KD_SYM_LOCAL,	0),
	KD_SYM(kd_down_write_trylock,		KD_SYM_LOCAL,	0),
};
static_assert(ARRAY_SIZE(kd_syms) <= KD_MAX_SYMS);

static long kd_get_info(struct kd_info __user *uarg)
{
	struct kd_info *info;
	long ret = 0;

	info = kzalloc(sizeof(*info), GFP_KERNEL);
	if (!info)
		return -ENOMEM;
	info->abi = KD_ABI_VERSION;
	info->jit_exit = (unsigned long)kd_jit_exit;
	info->pcpu_task = KD_PCPU(task);
	info->pcpu_canary = KD_PCPU(canary);
	info->pcpu_stack_top = KD_PCPU(stack_top);
	info->pcpu_root = KD_PCPU(root);
	info->pcpu_exit_ip = KD_PCPU(exit_ip);
	info->pcpu_resume = KD_PCPU(resume);
	info->pcpu_aux = KD_PCPU(aux);
	info->pcpu_exit_code = KD_PCPU(exit_code);
	info->pcpu_anc = KD_PCPU(anc);
	info->pcpu_pinned = KD_PCPU(pinned);
	if (cpu_feature_enabled(X86_FEATURE_SMAP))
		info->task_pf_off = offsetof(struct task_struct, pagefault_disabled);
	info->src_current_task = (unsigned long)&current_task;
#ifdef CONFIG_STACKPROTECTOR
	info->src_stack_canary = (unsigned long)&__stack_chk_guard;
#endif
	info->src_stack_top = (unsigned long)&cpu_current_top_of_stack;
	info->nr_syms = ARRAY_SIZE(kd_syms);
	memcpy(info->syms, kd_syms, sizeof(kd_syms));

	if (copy_to_user(uarg, info, sizeof(*info)))
		ret = -EFAULT;
	kfree(info);
	return ret;
}

static long kd_set_enable(u32 __user *uarg)
{
	u32 on;

	if (get_user(on, uarg))
		return -EFAULT;
	if (on) {
		struct kd_site *s;
		unsigned int b;

		/*
		 * A daemon starts. Images of an earlier one may still be
		 * loaded, with their report budgets used up: such a site
		 * handed back at every miss and no daemon ever heard of it
		 * again (seen with the mmap lock sites after several daemon
		 * sessions in one boot, lkp-macro-20261119 section 6.5). Give
		 * every site its budgets back, so the new daemon learns what
		 * the image lacks and replaces it.
		 */
		mutex_lock(&kd_image_mutex);
		for (b = 0; b < ARRAY_SIZE(kd_sites); b++)
			hlist_for_each_entry(s, &kd_sites[b], hash) {
				atomic_set(&s->miss_budget, KD_MISS_BUDGET);
				atomic_set(&s->hb_budget, 256);
				atomic_set(&s->rg_budget, KD_RG_BUDGET);
			}
		mutex_unlock(&kd_image_mutex);
		static_branch_enable(&kd_delegation);
	} else {
		static_branch_disable(&kd_delegation);
	}
	return 0;
}

static long kd_fixup_query(struct kd_fixup_query __user *uarg)
{
	const struct exception_table_entry *e;
	struct kd_fixup_query q;

	if (copy_from_user(&q, uarg, sizeof(q)))
		return -EFAULT;
	/* Module text cannot go away meanwhile (kd_text_gone()). */
	mutex_lock(&kd_image_mutex);
	e = kd_orig_extable(q.addr);
	q.fixup = e ? kd_ex_fixup(e) : 0;
	q.data = e ? e->data : 0;
	q.allowed = e && kd_ex_allowed(e);
	mutex_unlock(&kd_image_mutex);
	return copy_to_user(uarg, &q, sizeof(q)) ? -EFAULT : 0;
}

long kd_image_ioctl(unsigned int cmd, unsigned long arg)
{
	void __user *uarg = (void __user *)arg;

	switch (cmd) {
	case KD_IOC_INFO:
		return kd_get_info(uarg);
	case KD_IOC_READ:
		return kd_read_kernel(uarg);
	case KD_IOC_IMAGE_ALLOC:
		return kd_image_alloc(uarg);
	case KD_IOC_IMAGE_LOAD:
		return kd_image_load(uarg);
	case KD_IOC_SITE_DROP:
		return kd_site_drop(uarg);
	case KD_IOC_ENABLE:
		return kd_set_enable(uarg);
	case KD_IOC_TEXT:
		return kd_text_query(uarg);
	case KD_IOC_FIXUP:
		return kd_fixup_query(uarg);
	}
	return -ENOTTY;
}
