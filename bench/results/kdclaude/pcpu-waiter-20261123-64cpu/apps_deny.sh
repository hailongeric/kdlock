#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# apps_deny.sh TAG: FxMark (MWRM, MRDM), LevelDB (8 GB, IntervalVM), Metis,
# Apache (one process and default) and will-it-scale lock1 with the
# per-CPU deny list: kd off, two learning passes, kd on; one run per point.
T=${1:?tag}
R=$(cd "$(dirname "$0")" && pwd)/..
. $R/final-20261121-64cpu/set.sh
W="${AD_WORKERS:-8 16 32 48 64}"
export WORKERS="$W" WIS_TESTS=lock1
export ALLOW="api torture mm lkp paper grid" KD_ALLOW=/root/allow_ad.txt KD_STATE=/root/kds_ad.json
O=/root/ad; mkdir -p $O
AL=/root/host_fs/kdlock/bench/allow
for a in $ALLOW; do cat $AL/$a.txt; done > $KD_ALLOW
check() {
	local i
	for i in $(seq 150); do pgrep -f "[k]d_daemon.py" > /dev/null || break; sleep 2; done
	echo "$1 $(date +%T) | $(python3 /root/host_fs/kdlock/bench/vm/pcpu.py obj_stock memcg_stock 2>&1 | sed -E 's/: acquired set on ([0-9]+) of [0-9]+ CPUs:/ \1/' | tr '\n' ' ')| $(awk '$1~/^(delegated|handback|hb_frontier|hb_miss|hb_region|done_in_region)$/{printf "%s %s ", $1, $2}' /sys/kernel/debug/kdlock_stats) | complaints $(dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU')" >> $O/$T.txt
}
pass() {	# pass MODE TAG
	bash $R/appgrid-20261118-64cpu/app_grid.sh $1 $2 wis fxmark metis apache > $O/$2-grid.out 2>&1; check "$2 grid"
	bash $R/plain-20261119-64cpu/ivm_apps.sh $1 $2 leveldb > $O/$2-ldb.out 2>&1; check "$2 leveldb"
}
check "$T start $(uname -r)"
pass off $T-off
rm -f $KD_STATE
for i in 1 2; do WORKERS="16 48 64" pass on $T-learn$i; done
pass on $T-on
echo "AD_DONE $(date +%F_%T)" >> $O/$T.txt
