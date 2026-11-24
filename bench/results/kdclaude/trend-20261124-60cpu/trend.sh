#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# trend.sh TAG: the eight benchmarks of deleg-analysis-20261123-64cpu plus the
# shared UDP socket (app_grid.sh udp) at 1 8 16 32 48 60 workers (60, not 64:
# the host's 64 CPUs all busy lowered its clock), host A at 2.8 GHz. In one
# boot: kd off, profiles at 60 (prof60.sh), three learning passes at 16 48
# 60, kd on, profiles at 60. TR_MODE=native: the native pass and its
# profiles only (on kdnat21). One run per point; counters and per-CPU lock
# bytes after each step in /root/tr/TAG.txt.
T=${1:?tag}
S=$(cd "$(dirname "$0")" && pwd); R=$S/..
. $R/final-20261121-64cpu/set.sh
W="${TR_WORKERS:-1 8 16 32 48 60}"
export ALLOW="api torture mm lkp paper grid net" KD_ALLOW=/root/allow_tr.txt KD_STATE=/root/kds_tr.json
export LDB_VARIANTS=ivm WIS_TESTS="mmap1 mmap2 brk1 lock1" ONLY='^fio-randwrite-shared$' UDP_S=8
O=/root/tr; mkdir -p $O
AL=/root/host_fs/kdlock/bench/allow
for a in $ALLOW; do cat $AL/$a.txt; done > $KD_ALLOW
check() {
	local i
	for i in $(seq 150); do pgrep -f "[k]d_daemon.py" > /dev/null || break; sleep 2; done
	echo "$1 $(date +%T) | $(python3 /root/host_fs/kdlock/bench/vm/pcpu.py obj_stock memcg_stock 2>&1 | sed -E 's/: acquired set on ([0-9]+) of [0-9]+ CPUs:/ \1/' | tr '\n' ' ')| $([ -r /sys/kernel/debug/kdlock_stats ] && awk '$1~/^(delegated|handback|hb_frontier|hb_pinned|hb_miss|hb_region|done_in_region|img_fixup)$/{printf "%s %s ", $1, $2}' /sys/kernel/debug/kdlock_stats) | complaints $(dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU')" >> $O/$T.txt
}
pass() {	# pass MODE TAG [WORKERS]
	local w=${3:-$W}
	WORKERS="$w" bash $R/appgrid-20261118-64cpu/app_grid.sh $1 $2 wis fxmark apache udp > $O/$2-grid.out 2>&1; check "$2 grid"
	WORKERS="$w" bash $R/plain-20261119-64cpu/ivm_apps.sh $1 $2 leveldb > $O/$2-ldb.out 2>&1; check "$2 leveldb"
	NS="$w" PN=999 bash $R/paper-apps-20261120-64cpu/cases.sh $1 $2 fio > $O/$2-fio.out 2>&1; check "$2 fio"
}
check "$T start $(uname -r) host freq $(cat /proc/cpuinfo | grep -m1 'model name' | cut -d: -f2)"
if [ "${TR_MODE:-kd}" = native ]; then
	pass native $T-native
	bash $S/prof60.sh native $T > $O/$T-prof-native.out 2>&1; check "$T prof native"
	echo "TR_DONE $(date +%F_%T)" >> $O/$T.txt
	exit 0
fi
pass off $T-off
bash $S/prof60.sh off $T > $O/$T-prof-off.out 2>&1; check "$T prof off"
rm -f $KD_STATE
for i in 1 2 3; do pass on $T-learn$i "16 48 60"; done
pass on $T-on
bash $S/prof60.sh on $T > $O/$T-prof-on.out 2>&1; check "$T prof on"
echo "TR_DONE $(date +%F_%T)" >> $O/$T.txt
