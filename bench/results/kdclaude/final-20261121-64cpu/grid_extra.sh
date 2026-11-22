#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# grid_extra.sh: lock1 and FxMark (MWRM, MRDM) with their contended lock
# users allowed (bench/allow/grid.txt). One boot: two passes without the
# daemon, two learning passes, two passes with it; the per-CPU lock bytes
# and the counters after each (/root/gxres/checks.txt).
S=$(cd "$(dirname "$0")" && pwd); R=$S/..
. $S/set.sh
export WORKERS="${GX_WORKERS:-8 16 32 48 64}" WIS_TESTS=lock1
export ALLOW="api torture mm lkp paper grid" KD_ALLOW=/root/allow_gx.txt KD_STATE=/root/kds_gx.json
O=/root/gxres; mkdir -p $O
AL=/root/host_fs/kdlock/bench/allow
for a in $ALLOW; do cat $AL/$a.txt; done > $KD_ALLOW
check() {
	local i b c
	for i in $(seq 150); do pgrep -f "[k]d_daemon.py" > /dev/null || break; sleep 2; done
	b=$(python3 /root/host_fs/kdlock/bench/vm/pcpu.py obj_stock memcg_stock 2>&1 |
		sed -E 's/: acquired set on ([0-9]+) of [0-9]+ CPUs:/ \1/' | tr '\n' ' ')
	c=$(awk '$1=="delegated"||$1=="handback"||$1=="hb_region"||$1=="done_in_region"||$1=="hb_miss"{printf "%s %s ", $1, $2}' /sys/kernel/debug/kdlock_stats)
	echo "$1 $(date +%T) | $b| $c" >> $O/checks.txt
}
check "start $(uname -r)"
for t in gx1 gx2; do
	bash $R/appgrid-20261118-64cpu/app_grid.sh off $t wis fxmark > $O/$t-off.out 2>&1; check "$t off"
done
for t in gl1 gl2; do
	WORKERS="16 48 64" bash $R/appgrid-20261118-64cpu/app_grid.sh on $t wis fxmark > $O/$t.out 2>&1; check "$t learn"
done
for t in gx1 gx2; do
	bash $R/appgrid-20261118-64cpu/app_grid.sh on $t wis fxmark > $O/$t-on.out 2>&1; check "$t on"
done
dmesg | grep -ciE "BUG:|lockup|hung_task|blocked for more|rcu.*stall" > $O/complaints-count.txt
echo "GX_DONE $(date +%F_%T)" >> $O/checks.txt
