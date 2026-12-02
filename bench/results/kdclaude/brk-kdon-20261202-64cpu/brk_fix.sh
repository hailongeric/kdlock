#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# brk_fix.sh TAG: the parking fix (kd_rwsem_park_own, kernel kdall45) in
# one boot, no daemon (kd off), the switch flipped between runs:
#   brk1 at 32 and 64 threads, 8 rounds, own 0 / 1 alternating
#   mmap1 and page_fault3 at 64 threads, 3 rounds
#   Apache with one process at 32 and 60 threads (app_grid.sh off), 2
#   rounds: the case parking was made for (LOCKS.md)
# Every kd counter per will-it-scale run. Output /root/brk/TAG and
# /root/appgrid/runs.txt (tags TAG-own0, TAG-own1).
T=${1:?tag}
O=/root/brk/$T; mkdir -p $O
W=/root/lkpbench/wis-upstream
P=/sys/module/kernel/parameters
A=/root/host_fs/kdlock/bench/results/kdclaude/appgrid-20261118-64cpu/app_grid.sh
stats() { grep -v "^#" /sys/kernel/debug/kdlock_stats; }
point() {	# point OWN TEST N
	local v
	echo $1 > $P/kd_rwsem_park_own
	stats > $O/s0
	v=$(cd /tmp && timeout 90 $W/${2}_threads -t $3 -s 6 2>&1 | grep "^average:" | cut -d: -f2)
	stats > $O/s1
	echo "$T own$1 $2 $3 ${v:-0} | $(paste $O/s0 $O/s1 | awk '{d=$4-$2; if (d) printf "%s %d ", $1, d}')" >> $O/summary.txt
}
echo "$T start $(uname -r) $(date +%T)" >> $O/summary.txt
for r in 1 2 3 4 5 6 7 8; do for o in 0 1; do point $o brk1 32; point $o brk1 64; done; done
for r in 1 2 3; do for o in 1 0; do point $o mmap1 64; point $o page_fault3 64; done; done
for r in 1 2; do for o in 1 0; do
	echo $o > $P/kd_rwsem_park_own
	WORKERS="32 60" bash $A off $T-own$o apache > $O/apache-$r-$o.out 2>&1
done; done
echo 1 > $P/kd_rwsem_park_own
echo "$T done $(date +%T) complaints $(dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall')" >> $O/summary.txt
echo BRK_FIX_DONE >> $O/summary.txt
