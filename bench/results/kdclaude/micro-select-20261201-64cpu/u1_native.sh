#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# u1_native.sh: native screening of every micro-benchmark candidate on the
# native twin (kdnat26), 16 and 64 workers, 6 s per point, a flat profile at
# 64 workers (lock share, pass.py). Suites: the real-API stress program,
# will-it-scale (threads and processes), stress-ng, vm-scalability, perf
# bench, hackbench, ebizzy, tlbflush, UnixBench. No application (those are
# the macro set). Output in /root/lkpres, tag u1.
S=$(cd "$(dirname "$0")" && pwd)/screen.sh
O=/root/lkpres; mkdir -p $O
export NS="16 64" DUR=6
bash $S native u1 api wis wisp sng vms hackbench futex ebizzy tlbflush unixbench wis2 wisp2 sng2 vms2 perfb > $O/u1-native.out 2>&1
echo "U1_DONE $(date +%T)" >> $O/progress.txt
