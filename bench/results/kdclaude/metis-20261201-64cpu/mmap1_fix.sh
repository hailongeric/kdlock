#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# mmap1_fix.sh TAG: will-it-scale mmap1 on kdall44 (fresh boot) with the
# daemon before and after the change of README section 9 (deny accounting
# and build order), every lock user allowed, one boot:
#   off      no daemon: 16, 32, 48, 64 threads, 6 s, two rounds
#   before   the previous daemon (/root/jit_before, HEAD~ of kd_daemon.py),
#            new state: 12 learning runs at 64 threads (10 s), then 16-64,
#            two rounds; its images dropped afterwards
#   after    the changed daemon, new state: the same
# Counters per run, daemon logs. Output /root/metis/TAG.
T=${1:?tag}
B=/root/host_fs/kdlock/bench; J=/root/host_fs/kdlock/jit
O=/root/metis/$T; mkdir -p $O
W=/root/lkpbench/wis-upstream
stats() { grep -v "^#" /sys/kernel/debug/kdlock_stats; }
complaints() { dmesg | grep -ciE "BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU"; }
pc() { echo "$T pcpu $1 $(python3 $B/vm/pcpu.py obj_stock memcg_stock 2>&1 | tr '\n' ' ')" >> $O/summary.txt; }
point() {	# point STEP N SECONDS
	local v l0 l1 L=$O/kdd-${1%%-*}.log
	stats > $O/s0; l0=$(wc -l < $L 2>/dev/null || echo 0)
	v=$(cd /tmp && timeout 90 $W/mmap1_threads -t $2 -s $3 2>&1 | grep "^average:" | cut -d: -f2)
	stats > $O/s1; l1=$(wc -l < $L 2>/dev/null || echo 0)
	echo "$T $1 $2 ${v:-0} log $l0-$l1 | $(paste $O/s0 $O/s1 | awk '{d=$4-$2; if (d) printf "%s %d ", $1, d}')" >> $O/summary.txt
}
daemon() {	# daemon DIR STEP: start the daemon of DIR with a new state
	rm -f /root/kds_fix-$2.json
	(cd $1 || exit 1; setsid nohup /root/kdvenv/bin/python -u kd_daemon.py --state /root/kds_fix-$2.json \
		--allow $B/allow/all.txt -v > $O/kdd-$2.log 2>&1 < /dev/null & echo $! > $O/kdd.pid)
	sleep 8
}
stop() {
	kill -INT $(cat $O/kdd.pid)
	for i in $(seq 120); do pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null || break; sleep 1; done
}
c0=$(complaints)
echo "$T start $(uname -r) $(date +%T)" >> $O/summary.txt
for r in 1 2; do for n in 16 32 48 64; do point off $n 6; done; done
for v in before after; do
	[ $v = before ] && D=/root/jit_before || D=$J
	daemon $D $v
	for i in $(seq 12); do point $v-learn 64 10; done
	for r in 1 2; do for n in 16 32 48 64; do point $v $n 6; done; done
	stop
	/root/kdvenv/bin/python $B/vm/kd_drop_sites.py $O/kdd-$v.log >> $O/drops.txt 2>&1
	pc after-$v
done
echo "$T done $(date +%T) complaints $(( $(complaints) - c0 ))" >> $O/summary.txt
echo MMAP1_FIX_DONE >> $O/summary.txt
