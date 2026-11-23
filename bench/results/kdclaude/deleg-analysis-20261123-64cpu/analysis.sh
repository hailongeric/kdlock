#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# analysis.sh TAG: the eight benchmarks that lose against more cores (fio on
# one file, will-it-scale mmap1 mmap2 brk1 lock1, FxMark MWRM MRDM, Apache,
# LevelDB 8 GB) without and with delegation, in one boot: kd off at 1-64
# workers, profiles at 64 (prof_pass.sh), three learning passes, kd on at
# 1-64, profiles at 64. One run per point. Per-CPU lock bytes and counters
# after each step: /root/da/TAG.txt.
T=${1:?tag}
S=$(cd "$(dirname "$0")" && pwd); R=$S/..
. $R/final-20261121-64cpu/set.sh
W="${DA_WORKERS:-1 8 16 32 48 64}"
export ALLOW="api torture mm lkp paper grid" KD_ALLOW=/root/allow_da.txt KD_STATE=/root/kds_da.json
export LDB_VARIANTS=ivm WIS_TESTS="mmap1 mmap2 brk1 lock1" ONLY='^fio-randwrite-shared$'
O=/root/da; mkdir -p $O
AL=/root/host_fs/kdlock/bench/allow
for a in $ALLOW; do cat $AL/$a.txt; done > $KD_ALLOW
check() {
	local i
	for i in $(seq 150); do pgrep -f "[k]d_daemon.py" > /dev/null || break; sleep 2; done
	echo "$1 $(date +%T) | $(python3 /root/host_fs/kdlock/bench/vm/pcpu.py obj_stock memcg_stock 2>&1 | sed -E 's/: acquired set on ([0-9]+) of [0-9]+ CPUs:/ \1/' | tr '\n' ' ')| $(awk '$1~/^(delegated|handback|hb_frontier|hb_pinned|hb_miss|hb_region|done_in_region)$/{printf "%s %s ", $1, $2}' /sys/kernel/debug/kdlock_stats) | complaints $(dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU')" >> $O/$T.txt
}
pass() {	# pass MODE TAG [WORKERS]
	local w=${3:-$W}
	WORKERS="$w" bash $R/appgrid-20261118-64cpu/app_grid.sh $1 $2 wis fxmark apache > $O/$2-grid.out 2>&1; check "$2 grid"
	WORKERS="$w" bash $R/plain-20261119-64cpu/ivm_apps.sh $1 $2 leveldb > $O/$2-ldb.out 2>&1; check "$2 leveldb"
	NS="$w" PN=999 bash $R/paper-apps-20261120-64cpu/cases.sh $1 $2 fio > $O/$2-fio.out 2>&1; check "$2 fio"
}
# DA_MODE=native: the native pass only (on the native twin). DA_PROF=0: no
# profiles.
check "$T start $(uname -r)"
if [ "${DA_MODE:-kd}" = native ]; then
	pass native $T-native
	echo "DA_DONE $(date +%F_%T)" >> $O/$T.txt
	exit 0
fi
pass off $T-off
[ "${DA_PROF:-1}" = 1 ] && { bash $S/prof_pass.sh off $T-p > $O/$T-prof-off.out 2>&1; check "$T prof off"; }
rm -f $KD_STATE
for i in 1 2 3; do pass on $T-learn$i "16 48 64"; done
pass on $T-on
[ "${DA_PROF:-1}" = 1 ] && { bash $S/prof_pass.sh on $T-p > $O/$T-prof-on.out 2>&1; check "$T prof on"; }
echo "DA_DONE $(date +%F_%T)" >> $O/$T.txt
