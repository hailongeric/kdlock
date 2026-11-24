#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0
"""ksample_report.py SAMPLES [--map IMAGE_MAP] [--kallsyms FILE] [--nodes N]
[--top K]: a ksample profile by function, kernel and copy.

An IP in a published image is attributed to the source instruction it
copies (kd_daemon.py --image-map; the last image published at that
address), shown as "copy:function". Categories: the copies' execution
("copy"), waiting for a lock or an era (kd_wait_*, kd_q_lock_slow,
kd_rw_era_wait, kd_rwsem_spin_for, kd_mutex_*, the native slow paths), the
combining machinery (kd_session, kd_exec_one, kd_jit_*, kd_finish_resume),
other kernel code, user space. Per node: CPUs split evenly into --nodes.
Run in the guest, in the boot the samples were taken in (kallsyms).
"""
import argparse, bisect, collections, json

ap = argparse.ArgumentParser()
ap.add_argument("samples")
ap.add_argument("--map", action="append", default=[])
ap.add_argument("--kallsyms", default="/proc/kallsyms")
ap.add_argument("--nodes", type=int, default=2)
ap.add_argument("--cpus", type=int, default=64)
ap.add_argument("--top", type=int, default=25)
ap.add_argument("--at", type=float, help="epoch seconds within the profile: images published "
                "later are left out (an address can hold several images over a run)")
args = ap.parse_args()

syms = []
for line in open(args.kallsyms):
    p = line.split()
    if len(p) >= 3 and p[1] in "tTwW":
        syms.append((int(p[0], 16), p[2]))
syms.sort()
skeys = [a for a, _ in syms]


def ksym(a):
    i = bisect.bisect_right(skeys, a) - 1
    return syms[i][1] if i >= 0 and a - syms[i][0] < 0x100000 else "[?%x]" % (a >> 20)


images = []     # (base, end, offsets, sources), later ones win
for path in args.map:
    try:
        lines = open(path).readlines()
    except OSError:
        continue                # no image published (kd off)
    for line in lines:
        try:
            d = json.loads(line)
        except ValueError:
            continue
        m = d["map"]
        if args.at is not None and d.get("t", 0) > args.at:
            continue
        images.append((d["base"], d["base"] + d["size"], [o for o, _ in m], [s for _, s in m],
                       d.get("hot", d["size"])))


def image_src(a):
    """Source address of the copied instruction at a, "stub" for the cold
    section (exit stubs, landing pads), None outside every image."""
    for base, end, offs, srcs, hot in reversed(images):
        if base <= a < end:
            if a - base >= hot:
                return "stub"
            i = bisect.bisect_right(offs, a - base) - 1
            return srcs[i] if i >= 0 else None
    return None


# Inside copies: what kind of work.
PAGE = ("get_page_from_freelist", "__rmqueue", "rmqueue", "free_unref", "__free_pages", "free_frozen",
        "prep_compound", "__mod_zone_page_state", "mod_node_page_state", "__mod_node_page_state",
        "try_to_claim_block", "find_suitable_fallback", "move_freepages", "__alloc_frozen_pages",
        "__alloc_pages", "folios_put", "free_pcppages", "__free_one_page", "zone_watermark",
        "__zone_watermark", "expand", "del_page_from_free_list", "__putback_isolated", "split_page",
        "post_alloc_hook", "free_one_page", "decay_pcp", "drain_pages", "nr_free")
SLAB = ("kmem_cache_", "__kmem_cache", "___slab_alloc", "__slab_alloc", "__slab_free", "slab_",
        "refill_", "__refill", "allocate_slab", "new_slab", "discard_slab", "kfree", "__kfree",
        "kvfree", "mas_alloc", "mas_destroy", "mt_free", "sheaf", "__pcs_", "pcs_", "barn_",
        "rcu_free_sheaf", "free_to_pcs", "alloc_from_pcs", "memcg_slab", "obj_cgroup", "__memcg_slab")


def copy_kind(func):
    if func.startswith(PAGE):
        return "page allocator"
    if func.startswith(SLAB):
        return "slab"
    return "other"


WAIT = ("kd_wait_", "kd_q_lock_slow", "kd_rw_era_wait", "kd_rwsem_spin_for", "kd_mutex_sleep",
        "kd_mutex_can_spin", "native_queued_spin_lock_slowpath", "osq_lock", "rwsem_spin_on_owner",
        "__raw_callee_save___kvm_vcpu_is_preempted", "rwsem_down_", "kd_era")
MACH = ("kd_session", "kd_exec_one", "kd_jit_", "kd_finish_resume", "kd_resume", "kd_nested",
        "kd_prepare_offer", "kd_q_queue", "kd_spin_lock", "kd_down_write", "kd_up_write", "kd_rwsem_")


def classify(name):
    if name.startswith("copy:"):
        return "copy"
    if name == "[user]":
        return "user"
    if name.startswith(WAIT):
        return "wait"
    if name.startswith(MACH):
        return "combining"
    return "kernel"


per_node = [collections.Counter() for _ in range(args.nodes)]
by_name = collections.Counter()
copy_by_func = collections.Counter()
lost = 0
total = 0
for line in open(args.samples):
    p = line.split()
    if p[0] == "lost":
        lost += int(p[2])
        continue
    cpu, ip, n = int(p[0]), int(p[1], 16), int(p[2])
    if ip == 0:
        name = "[user]"
    else:
        src = image_src(ip) if ip >= 0xffffffffc0000000 else None
        if src == "stub":
            name = "copy:[stubs]"
        else:
            name = "copy:" + ksym(src) if src is not None else ksym(ip)
    node = min(cpu * args.nodes // args.cpus, args.nodes - 1)
    per_node[node][classify(name)] += n
    by_name[name] += n
    total += n

print("samples %d, lost records %d" % (total, lost))
cats = ("copy", "combining", "wait", "kernel", "user")
print("| node | samples | " + " | ".join(cats) + " |")
print("|---|---|" + "---|" * len(cats))
for i, c in enumerate(per_node):
    s = sum(c.values()) or 1
    print("| %d | %d | " % (i, sum(c.values())) + " | ".join("%.1f %%" % (100.0 * c[k] / s) for k in cats) + " |")
print()
kinds = collections.Counter()
for name, n in by_name.items():
    if name.startswith("copy:"):
        kinds["stubs" if name == "copy:[stubs]" else copy_kind(name[5:])] += n
ct = sum(kinds.values()) or 1
print("copy samples %d: " % sum(kinds.values()) +
      ", ".join("%s %d (%.0f %%)" % (k, kinds[k], 100.0 * kinds[k] / ct)
                for k in ("page allocator", "slab", "other", "stubs")))
print()
print("| share | function |")
print("|---|---|")
for name, n in by_name.most_common(args.top):
    print("| %.2f %% | %s |" % (100.0 * n / total, name))
