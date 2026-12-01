#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# mm_contrast_kd.sh TAG: will-it-scale mmap1 (64 threads, 6 s) and Metis
# wrmem (64 workers) on kdall44 (fresh boot), every lock user allowed: kd
# off (one run each); one daemon (new state, allow all): mmap1 learned for
# six 10 s runs and measured twice, then Metis learned for four runs and
# measured twice (mmap1 first: Metis gets vm_mmap_pgoff, a site the two
# share, denied). Counters per run; the daemon log's line numbers around
# each run, to split its reports by workload. Output /root/metis/TAG.
T=${1:?tag}
B=/root/host_fs/kdlock/bench; J=/root/host_fs/kdlock/jit
O=/root/metis/$T; mkdir -p $O
M=/root/appbench/ivm/metis W=/root/lkpbench/wis-upstream ST=/root/kds_mmc.json
stats() { grep -v "^#" /sys/kernel/debug/kdlock_stats; }
complaints() { dmesg | grep -ciE "BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU"; }
mmap1() { cd /tmp && timeout 60 $W/mmap1_threads -t 64 -s ${1:-6} 2>&1 | grep "^average:" | cut -d: -f2; cd /; }
metis() { local t0 t1; cd $M; t0=$(date +%s.%N); timeout 600 taskset -c 0-63 ./obj/app/wrmem -p 64 > $O/out-metis.txt 2>&1
	t1=$(date +%s.%N); cd /; awk -v a=$t0 -v b=$t1 'BEGIN {printf "%.3f s\n", b - a}'; }
point() {	# point STEP CMD...: one run, counters and daemon log lines around it
	local step=$1 v l0 l1; shift
	stats > $O/s0; l0=$(wc -l < $O/kdd.log 2>/dev/null || echo 0)
	v=$("$@")
	stats > $O/s1; l1=$(wc -l < $O/kdd.log 2>/dev/null || echo 0)
	echo "$T $step $1 $v log $l0-$l1 | $(paste $O/s0 $O/s1 | awk '{d=$4-$2; if (d) printf "%s %d ", $1, d}')" >> $O/summary.txt
}
c0=$(complaints)
echo "$T start $(uname -r) $(date +%T)" >> $O/summary.txt
point off mmap1; point off metis
rm -f $ST
(cd $J || exit 1; setsid nohup /root/kdvenv/bin/python -u kd_daemon.py --state $ST --allow $B/allow/all.txt -v \
	> $O/kdd.log 2>&1 < /dev/null & echo $! > $O/kdd.pid)
sleep 8
for i in 1 2 3 4 5 6; do point learn mmap1 10; done
point on mmap1; point on mmap1
for i in 1 2 3 4; do point learn metis; done
point on metis; point on metis
kill -INT $(cat $O/kdd.pid)
for i in $(seq 120); do pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null || break; sleep 1; done
echo "$T pcpu $(python3 $B/vm/pcpu.py obj_stock memcg_stock 2>&1 | tr '\n' ' ')" >> $O/summary.txt
echo "$T done $(date +%T) complaints $(( $(complaints) - c0 ))" >> $O/summary.txt
echo MMC_KD_DONE >> $O/summary.txt
