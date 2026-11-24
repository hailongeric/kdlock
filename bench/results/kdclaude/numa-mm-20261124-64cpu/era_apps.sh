#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# era_apps.sh TAG: kd_rw_era_session 1 against 0 (kdall41) on the rwsem
# users of the benchmark set, in one boot: will-it-scale brk1 mmap1 mmap2,
# FxMark MRDM, Apache, LevelDB, fio at 8 16 32 48 60 workers. kd off, three
# learning passes (at 16 48 60, kd_rw_era_session 1), then delegated runs
# alternating 1, 0, 1, 0 with the same state (the images do not depend on
# the switch). One run per point and pass; counters after each step in
# /root/ea/TAG.txt.
T=${1:?tag}
S=$(cd "$(dirname "$0")" && pwd); R=$S/..
. $R/final-20261121-64cpu/set.sh
W="${EA_WORKERS:-8 16 32 48 60}"
E=/sys/module/kernel/parameters/kd_rw_era_session
export ALLOW="api torture mm lkp paper grid net" KD_ALLOW=/root/allow_ea.txt KD_STATE=/root/kds_ea.json
export LDB_VARIANTS=ivm WIS_TESTS="brk1 mmap1 mmap2" FX_TYPES=MRDM ONLY='^fio-randwrite-shared$'
O=/root/ea; mkdir -p $O
AL=/root/host_fs/kdlock/bench/allow
for a in $ALLOW; do cat $AL/$a.txt; done > $KD_ALLOW
check() {
	local i
	for i in $(seq 150); do pgrep -f "[k]d_daemon.py" > /dev/null || break; sleep 2; done
	echo "$1 $(date +%T) era_session $(cat $E) | $(python3 /root/host_fs/kdlock/bench/vm/pcpu.py obj_stock memcg_stock 2>&1 | sed -E 's/: acquired set on ([0-9]+) of [0-9]+ CPUs:/ \1/' | tr '\n' ' ')| $(awk '$1~/^(delegated|handback|hb_frontier|hb_miss|hb_region|done_in_region|stop_era|era_gate)$/{printf "%s %s ", $1, $2}' /sys/kernel/debug/kdlock_stats) | complaints $(dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU')" >> $O/$T.txt
}
pass() {	# MODE TAG [WORKERS]
	local w=${3:-$W}
	WORKERS="$w" bash $R/appgrid-20261118-64cpu/app_grid.sh $1 $2 wis fxmark apache > $O/$2-grid.out 2>&1; check "$2 grid"
	WORKERS="$w" bash $R/plain-20261119-64cpu/ivm_apps.sh $1 $2 leveldb > $O/$2-ldb.out 2>&1; check "$2 leveldb"
	NS="$w" PN=999 bash $R/paper-apps-20261120-64cpu/cases.sh $1 $2 fio > $O/$2-fio.out 2>&1; check "$2 fio"
}
check "$T start $(uname -r)"
pass off $T-off
rm -f $KD_STATE
echo 1 > $E
for i in 1 2 3; do pass on $T-learn$i "16 48 60"; done
for k in 1 2; do
	echo 1 > $E; pass on $T-e1.$k
	echo 0 > $E; pass on $T-e0.$k
done
echo 1 > $E
echo "EA_DONE $(date +%F_%T)" >> $O/$T.txt
