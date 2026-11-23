#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# allow_all.sh: every contended lock user translated (no allow list, the
# daemon's deny list on) against the allow lists, one boot:
#   aa0 off; two learning passes without an allow list (fresh state
#   /root/kds_all.json); aa2 on without an allow list; aa1 on with the
#   allow lists, from a copy of that state (the daemon drops the images of
#   the sites the lists do not have, so what the listed sites learned is
#   the same in both).
# After every step the per-CPU lock bytes and counters (/root/aares/checks.txt).
S=$(cd "$(dirname "$0")" && pwd); R=$S/..
. $S/set.sh
O=/root/aares; mkdir -p $O
AL=/root/host_fs/kdlock/bench/allow
for a in api torture mm lkp paper grid; do cat $AL/$a.txt; done > /root/allow_lists.txt
cat $AL/all.txt > /root/allow_all.txt
check() {
	local i b c
	for i in $(seq 150); do pgrep -f "[k]d_daemon.py" > /dev/null || break; sleep 2; done
	b=$(python3 /root/host_fs/kdlock/bench/vm/pcpu.py obj_stock memcg_stock 2>&1 |
		sed -E 's/: acquired set on ([0-9]+) of [0-9]+ CPUs:/ \1/' | tr '\n' ' ')
	c=$(awk '$1=="delegated"||$1=="handback"||$1=="hb_region"||$1=="done_in_region"||$1=="hb_miss"{printf "%s %s ", $1, $2}' /sys/kernel/debug/kdlock_stats)
	echo "$1 $(date +%T) | $b| $c | complaints $(dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall')" >> $O/checks.txt
}
pass() {	# pass MODE TAG
	local m=$1 t=$2 b g
	for b in wis fxmark metis psearchy apache; do
		bash $R/appgrid-20261118-64cpu/app_grid.sh $m $t $b > $O/$t-$m-grid-$b.out 2>&1; check "$t $m grid-$b"
	done
	WORKERS="${LDB_WORKERS:-$WORKERS}" bash $R/plain-20261119-64cpu/ivm_apps.sh $m $t leveldb > $O/$t-$m-ldb.out 2>&1; check "$t $m leveldb"
	for g in $GROUPS_F; do
		bash $R/paper-apps-20261120-64cpu/cases.sh $m $t $g > $O/$t-$m-$g.out 2>&1; check "$t $m $g"
	done
}
W="${AA_WORKERS:-8 16 32 48 64}"
export WORKERS="$W" NS="$W"
check "start $(uname -r)"
pass off aa0
export ALLOW=all KD_ALLOW=/root/allow_all.txt KD_STATE=/root/kds_all.json
rm -f $KD_STATE
for t in al1 al2; do
	export WORKERS="8 32 60" NS="8 32 60" DUR=30 LDB_WORKERS="8 32"
	pass on $t
done
. $S/set.sh
export WORKERS="$W" NS="$W" ALLOW=all KD_ALLOW=/root/allow_all.txt KD_STATE=/root/kds_all.json; unset LDB_WORKERS
pass on aa2
cp /root/kds_all.json /root/kds_lists.json
export ALLOW="api torture mm lkp paper grid" KD_ALLOW=/root/allow_lists.txt KD_STATE=/root/kds_lists.json
pass on aa1
echo "AA_DONE $(date +%F_%T)" >> $O/checks.txt
