#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# brk_handoff.sh TAG: does the handoff bound make brk1's slow regime? kd
# off, kdall44, the running boot; six rounds, in each kd_rwsem_handoff_ms
# 4 (default), 1 and 0 in turn, brk1 at 32 and 64 threads (6 s), every kd
# counter per run. Output /root/brk/TAG.
T=${1:?tag}
O=/root/brk/$T; mkdir -p $O
W=/root/lkpbench/wis-upstream
P=/sys/module/kernel/parameters
H0=$(cat $P/kd_rwsem_handoff_ms)
stats() { grep -v "^#" /sys/kernel/debug/kdlock_stats; }
point() {	# point HANDOFF_MS N
	local v
	echo $1 > $P/kd_rwsem_handoff_ms
	stats > $O/s0
	v=$(cd /tmp && timeout 90 $W/brk1_threads -t $2 -s 6 2>&1 | grep "^average:" | cut -d: -f2)
	stats > $O/s1
	echo "$T h$1 $2 ${v:-0} | $(paste $O/s0 $O/s1 | awk '{d=$4-$2; if (d) printf "%s %d ", $1, d}')" >> $O/summary.txt
}
echo "$T start $(uname -r) $(date +%T) handoff_ms $H0" >> $O/summary.txt
for r in 1 2 3 4 5 6; do for h in 4 1 0; do point $h 32; point $h 64; done; done
echo $H0 > $P/kd_rwsem_handoff_ms
echo BRK_HANDOFF_DONE >> $O/summary.txt
