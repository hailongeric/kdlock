#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# brk_offcpu.sh TAG: brk1 at 32 and 64 threads (6 s), kd off, the defaults,
# ten runs each, every one under offcpu.bt and with every kd counter: which
# sleep the slow regime's threads take (README). kdall44, the running boot.
T=${1:?tag}
S=$(cd "$(dirname "$0")" && pwd)
O=/root/brk/$T; mkdir -p $O
W=/root/lkpbench/wis-upstream
stats() { grep -v "^#" /sys/kernel/debug/kdlock_stats; }
for r in 1 2 3 4 5 6 7 8 9 10; do for n in 32 64; do
	bpftrace $S/offcpu.bt > $O/off-$n-$r.txt 2>&1 &
	p=$!
	for i in $(seq 60); do grep -qE "^Attach|ERROR" $O/off-$n-$r.txt && break; sleep 0.5; done
	stats > $O/s0
	v=$(cd /tmp && timeout 90 $W/brk1_threads -t $n -s 6 2>&1 | grep "^average:" | cut -d: -f2)
	stats > $O/s1
	kill -INT $p; wait $p
	echo "$T $n $r ${v:-0} | $(paste $O/s0 $O/s1 | awk '{d=$4-$2; if (d) printf "%s %d ", $1, d}')" >> $O/summary.txt
done; done
echo BRK_OFFCPU_DONE >> $O/summary.txt
