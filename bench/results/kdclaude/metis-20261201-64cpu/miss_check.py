#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0
"""miss_check.py STATE SITE ADDR...: rebuild one site's image from a
daemon state (no loading) and say, for each ADDR (hex or name+0xoff),
whether it is in the learned code, decoded into the image, or left as a
code miss exit, and which copied instructions branch to it. For a miss that
repeats after it was learned (README section 8: unmapped_area_topdown+0x0
at vm_mmap_pgoff+0xe7). Run in the guest on the kernel the state belongs
to, with the daemon's Python, from jit/ (or with it on sys.path)."""
import json
import os
import sys

sys.path.insert(0, os.environ.get("KD_JIT", "/root/host_fs/kdlock/jit"))
from kdjit.kernel import Device, KernelView  # noqa: E402
from kdjit.translator import Learned, Translator  # noqa: E402

state, site = sys.argv[1], int(sys.argv[2], 16)
syms = {}
for l in open("/proc/kallsyms"):
    f = l.split()
    if len(f) >= 3 and f[1] in "tTwW":
        syms.setdefault(f[2], int(f[0], 16))


def addr_of(s):
    if s.startswith("0x"):
        return int(s, 16)
    name, _, off = s.partition("+")
    return syms[name] + (int(off, 16) if off else 0)


dev = Device("/dev/kdlock")
info = dev.info()
kv = KernelView(dev)
tr = Translator(kv, info, {})
data = json.load(open(state))
learned = Learned.from_json(data["sites"].get(str(site), {}))


def where(a):
    f = kv.func_of(a)
    n = kv.names(f) if f is not None else ()
    return "%s+%#x" % (n[0], a - f) if n else "%#x" % a


print("site %s: learned %d code, %d indirect, %d return entries" % (
    where(site), len(learned.code), len(learned.ind), len(learned.ret)))
image = tr.build(site, learned)
print("image: %d instructions, %d code miss exits" % (image.insns, len(tr.missing)))
for s in sys.argv[3:]:
    a = addr_of(s)
    refs = [(b, i.kind) for b, i in tr.ins.items() if getattr(i, "target", None) == a]
    print("%s (%#x): learned %s, decoded %s, miss exit %s, class %s" % (
        where(a), a, a in learned.code, a in tr.ins, a in tr.missing, tr.classify(a)))
    for b, k in sorted(refs)[:20]:
        print("  branch to it: %s %s" % (where(b), k))
print("code miss exits (first 40):", ", ".join(where(a) for a in sorted(tr.missing)[:40]))
