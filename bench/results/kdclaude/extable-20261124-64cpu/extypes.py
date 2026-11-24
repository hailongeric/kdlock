#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0
"""extypes.py VMLINUX: the exception-table entries of a vmlinux by type, and
for DEFAULT, FAULT, IMM_REG and ZEROPAD the instructions that carry them and
the functions they are in (run in the VM with /root/kdvenv/bin/python3 -I,
which has capstone). Output of kdall37's vmlinux: data/extypes-kdall37.txt."""
import struct, sys, collections, subprocess, capstone
path = sys.argv[1]
out = subprocess.run(["readelf", "-SW", path], capture_output=True, text=True).stdout
secs = {}
for line in out.splitlines():
    p = line.replace("[ ", "[").split()
    if len(p) > 5 and p[0].startswith("[") and p[0] != "[Nr]":
        secs[p[1]] = (int(p[3], 16), int(p[4], 16), int(p[5], 16))
f = open(path, "rb")
def read(vaddr, n):
    for name, (va, off, size) in secs.items():
        if va and va <= vaddr < va + size and name not in (".bss", "..bss"):
            f.seek(off + vaddr - va); return f.read(n)
    return None
va, off, size = secs["__ex_table"]
f.seek(off); data = f.read(size)
md = capstone.Cs(capstone.CS_ARCH_X86, capstone.CS_MODE_64)
TYPES = {1: "DEFAULT", 2: "FAULT", 3: "UACCESS", 17: "IMM_REG", 20: "ZEROPAD", 14: "DEFAULT_MCE_SAFE", 15: "FAULT_MCE_SAFE"}
allowed = {1, 2, 17, 20}
cnt = collections.Counter(); mn = collections.defaultdict(collections.Counter)
syms = {}
nm = subprocess.run(["nm", "-n", path], capture_output=True, text=True).stdout.split("\n")
addrs = []
for l in nm:
    p = l.split()
    if len(p) == 3 and p[1] in "tTwW": addrs.append((int(p[0], 16), p[2]))
import bisect
keys = [a for a, _ in addrs]
def func(a):
    i = bisect.bisect_right(keys, a) - 1
    return addrs[i][1] if i >= 0 else "?"
where = collections.defaultdict(collections.Counter)
for i in range(0, size, 12):
    insn, fixup, d = struct.unpack_from("<iii", data, i)
    a = (va + i + insn) & (2**64 - 1)
    t = d & 0xff
    cnt[t] += 1
    if t not in allowed: continue
    raw = read(a, 15)
    c = next(md.disasm(raw, a, 1), None) if raw else None
    m = c.mnemonic if c else "?"
    mn[t][m] += 1
    where[(t, m)][func(a)] += 1
for t, n in sorted(cnt.items()):
    print("type %2d %-16s %5d" % (t, TYPES.get(t, "?"), n))
for t in sorted(mn):
    print("\n== %s" % TYPES[t])
    for m, n in mn[t].most_common():
        print("  %-12s %5d  %s" % (m, n, ", ".join("%s" % f for f, _ in where[(t, m)].most_common(6))))
