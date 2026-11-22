#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# region_scan.sh: find the workload that leaves a per-CPU lock byte set.
# The final round's delegated passes, on a kernel with counters (kdall26),
# one benchmark or case group at a time; after each step the per-CPU lock
# bytes and the region counters go to /root/scanres/scan.txt:
#   STEP | obj_stock N [cpus] memcg_stock N [cpus] | delegated handback hb_region done_in_region
# A fresh daemon state (/root/kds_scan.json): two learning passes as in
# learn.sh, then SCAN_PASSES passes (default 1) at the 14 worker counts,
# ending early when a byte is found set at a check. Meanwhile the bytes are
# sampled every 3 s (/root/scanres/monitor.txt, a line when one is set: a
# CPU inside a region shows up for one sample, a byte left behind in every
# one from then on); the daemon's "handback with a region open" lines carry
# the CPU and the time to match.
S=$(cd "$(dirname "$0")" && pwd); R=$S/..
. $S/set.sh
export KD_STATE=/root/kds_scan.json
O=/root/scanres; mkdir -p $O
AL=/root/host_fs/kdlock/bench/allow
for a in $ALLOW; do cat $AL/$a.txt; done > $KD_ALLOW

check() {
	local b c i
	# A daemon still writing its state makes the next step refuse to start.
	for i in $(seq 150); do pgrep -f "[k]d_daemon.py" > /dev/null || break; sleep 2; done
	b=$(python3 /root/host_fs/kdlock/bench/vm/pcpu.py obj_stock memcg_stock 2>&1 |
		sed -E 's/: acquired set on ([0-9]+) of [0-9]+ CPUs:/ \1/' | tr '\n' ' ')
	c=$(awk '$1=="delegated"||$1=="handback"||$1=="hb_region"||$1=="done_in_region"{printf "%s %s ", $1, $2}' /sys/kernel/debug/kdlock_stats)
	echo "$1 $(date +%T) | $b| $c" >> $O/scan.txt
}

pass() {	# pass TAG: every step of one round, with a check after each
	local t=$1 b g
	for b in wis fxmark metis psearchy apache; do
		bash $R/appgrid-20261118-64cpu/app_grid.sh on $t $b > $O/$t-$b.out 2>&1
		check "$t $b"
	done
	WORKERS="${LDB_WORKERS:-$WORKERS}" bash $R/plain-20261119-64cpu/ivm_apps.sh on $t leveldb > $O/$t-ldb.out 2>&1
	check "$t leveldb"
	for g in $GROUPS_F; do
		bash $R/paper-apps-20261120-64cpu/cases.sh on $t $g > $O/$t-$g.out 2>&1
		check "$t $g"
	done
}

rm -f $KD_STATE
check "start $(uname -r)"
(while :; do
	b=$(python3 /root/host_fs/kdlock/bench/vm/pcpu.py obj_stock memcg_stock 2>&1 | grep -v "on 0 of" | tr '\n' ' ')
	[ -n "$b" ] && echo "$(date +%T) $b" >> $O/monitor.txt
	sleep 3
done) &
MON=$!
left() { awk -F"|" 'NR>1 && $2 !~ /obj_stock 0 .*memcg_stock 0 /{f=1} END{exit !f}' $O/scan.txt; }
W0=$WORKERS; N0=$NS; D0=$DUR
for t in sl1 sl2; do
	export WORKERS="8 32 60" NS="8 32 60" DUR=30 LDB_WORKERS="8 32"
	pass $t
	ONLY='^fsm1d-tmpfs$' NS="32 60 32 60 32 60 32 60 32 60" DUR=6 bash $R/paper-apps-20261120-64cpu/cases.sh on $t-fsm fsdir > $O/$t-fsm.out 2>&1
	check "$t fsm10"
	. $S/set.sh; export KD_STATE=/root/kds_scan.json
done
export WORKERS="$W0" NS="$N0" DUR=$D0; unset LDB_WORKERS
for i in $(seq ${SCAN_PASSES:-1}); do
	pass sr$i
	left && break
done
kill $MON
dmesg | grep -ciE "BUG:|lockup|hung_task|blocked for more|rcu.*stall" > $O/complaints-count.txt
echo "SCAN_DONE $(date +%F_%T)" >> $O/scan.txt
