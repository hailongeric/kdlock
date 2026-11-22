#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# on_recheck.sh TAG...: the delegated pass of round.sh again, one benchmark
# or case group at a time, with the per-CPU lock bytes read after each step
# (/root/recheck/bytes.txt: "TAG STEP TIME | obj_stock N [cpus] memcg_stock
# N [cpus] | delegated handback hb_region done_in_region" - the counters
# are 0 on a kernel without them). The daemon state of the round is kept.
S=$(cd "$(dirname "$0")" && pwd); R=$S/..
. $S/set.sh
O=/root/recheck; mkdir -p $O
AL=/root/host_fs/kdlock/bench/allow
for a in $ALLOW; do cat $AL/$a.txt; done > $KD_ALLOW

check() {
	local b c i
	# A daemon still writing its state makes the next step refuse to start.
	for i in $(seq 150); do pgrep -f "[k]d_daemon.py" > /dev/null || break; sleep 2; done
	b=$(python3 /root/host_fs/kdlock/bench/vm/pcpu.py obj_stock memcg_stock 2>&1 |
		sed -E 's/: acquired set on ([0-9]+) of [0-9]+ CPUs:/ \1/' | tr '\n' ' ')
	c=$(awk '$1=="delegated"||$1=="handback"||$1=="hb_region"||$1=="done_in_region"{printf "%s %s ", $1, $2}' /sys/kernel/debug/kdlock_stats)
	echo "$1 $(date +%T) | $b| $c" >> $O/bytes.txt
}

check "start $(uname -r)"
for t in "$@"; do
	for b in wis fxmark metis psearchy apache; do
		bash $R/appgrid-20261118-64cpu/app_grid.sh on $t $b > $O/$t-grid-$b.out 2>&1
		check "$t grid-$b"
	done
	bash $R/plain-20261119-64cpu/ivm_apps.sh on $t leveldb > $O/$t-ldb.out 2>&1
	check "$t leveldb"
	for g in $GROUPS_F; do
		bash $R/paper-apps-20261120-64cpu/cases.sh on $t $g > $O/$t-$g.out 2>&1
		check "$t $g"
	done
done
dmesg | grep -ciE "BUG:|lockup|hung_task|blocked for more|rcu.*stall" > $O/complaints-count.txt
echo "RECHECK_DONE $(date +%F_%T)" >> $O/bytes.txt
