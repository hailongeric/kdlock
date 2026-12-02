#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# brk_sample.sh TAG: where the CPU time goes in brk1's fast and slow runs.
# kd off, kdall44, the running boot; brk1 at 32 and 64 threads, 10 s, eight
# runs each; from the 4th to the 7th second ksample (IP samples only, no
# side-band records) on all CPUs, every kd counter around the run.
T=${1:?tag}
B=/root/host_fs/kdlock/bench/vm
O=/root/brk/$T; mkdir -p $O
W=/root/lkpbench/wis-upstream
[ -x /root/ksample ] || gcc -O2 -Wall -o /root/ksample $B/ksample.c || exit 1
stats() { grep -v "^#" /sys/kernel/debug/kdlock_stats; }
for r in 1 2 3 4 5 6 7 8; do for n in 32 64; do
	stats > $O/s0
	(cd /tmp && timeout 90 $W/brk1_threads -t $n -s 10 > $O/out-$n-$r.txt 2>&1) &
	p=$!
	sleep 4
	/root/ksample -d 3 > $O/s-$n-$r.samples
	wait $p
	stats > $O/s1
	v=$(grep "^average:" $O/out-$n-$r.txt | cut -d: -f2)
	echo "$T $n $r ${v:-0} | $(paste $O/s0 $O/s1 | awk '{d=$4-$2; if (d) printf "%s %d ", $1, d}')" >> $O/summary.txt
	python3 $B/ksample_report.py $O/s-$n-$r.samples --top 40 > $O/s-$n-$r.report 2>&1
done; done
echo BRK_SAMPLE_DONE >> $O/summary.txt
