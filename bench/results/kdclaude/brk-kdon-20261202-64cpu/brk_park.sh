#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# brk_park.sh TAG: which rule makes brk1's two regimes (README). kdall44,
# fresh boot, no daemon (kd off), brk1 at 32 and 64 threads (6 s), six
# rounds; in each round three settings in turn:
#   def     the defaults
#   nopark  writers never park for slow readers (kd_rwsem_park_drain_ns
#           at 10^9)
#   wspin   holders of the queue mutex spin up to 500 us before they sleep
#           on the count (kd_rwsem_wspin_ns 500000, default 50000)
# Every kd counter and the context switches per run. Output /root/brk/TAG.
T=${1:?tag}
O=/root/brk/$T; mkdir -p $O
W=/root/lkpbench/wis-upstream
P=/sys/module/kernel/parameters
D0=$(cat $P/kd_rwsem_park_drain_ns) S0=$(cat $P/kd_rwsem_wspin_ns)
stats() { grep -v "^#" /sys/kernel/debug/kdlock_stats; }
cs() { awk '/^ctxt/ {print $2}' /proc/stat; }
set_() {
	echo $D0 > $P/kd_rwsem_park_drain_ns; echo $S0 > $P/kd_rwsem_wspin_ns
	case $1 in
	nopark) echo 1000000000 > $P/kd_rwsem_park_drain_ns ;;
	wspin) echo 500000 > $P/kd_rwsem_wspin_ns ;;
	esac
}
point() {	# point SETTING N
	local v c0 c1
	stats > $O/s0; c0=$(cs)
	v=$(cd /tmp && timeout 90 $W/brk1_threads -t $2 -s 6 2>&1 | grep "^average:" | cut -d: -f2)
	stats > $O/s1; c1=$(cs)
	echo "$T $1 $2 ${v:-0} ctxt $((c1 - c0)) | $(paste $O/s0 $O/s1 | awk '{d=$4-$2; if (d) printf "%s %d ", $1, d}')" >> $O/summary.txt
}
echo "$T start $(uname -r) $(date +%T) park_drain $D0 wspin $S0" >> $O/summary.txt
for r in 1 2 3 4 5 6; do
	for s in def nopark wspin; do set_ $s; point $s 32; point $s 64; done
done
set_ def
echo "$T done $(date +%T) complaints $(dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall')" >> $O/summary.txt
echo BRK_PARK_DONE >> $O/summary.txt
