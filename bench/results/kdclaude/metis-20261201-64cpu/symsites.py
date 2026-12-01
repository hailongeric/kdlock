#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0
"""symsites.py LOG SYSTEM_MAP > sites.txt: name the site addresses of a
daemon log (kd_daemon.py -v) from the kernel's System.map ("ADDR
function+offset" per line). The kernels boot with nokaslr, so the map of
the kernel the log was written on names its addresses in any boot."""
import bisect
import re
import sys

addrs = sorted({int(a, 16) for a in re.findall(r"site (0x[0-9a-f]+)", open(sys.argv[1]).read())})
syms = []
for l in open(sys.argv[2]):
    f = l.split()
    if len(f) == 3 and f[1] in "tTwW":
        syms.append((int(f[0], 16), f[2]))
syms.sort()
keys = [a for a, _ in syms]
for a in addrs:
    i = bisect.bisect_right(keys, a) - 1
    print("%#x %s" % (a, "%s+%#x" % (syms[i][1], a - syms[i][0]) if i >= 0 else "?"))
