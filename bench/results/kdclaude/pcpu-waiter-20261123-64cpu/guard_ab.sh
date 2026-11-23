#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# guard_ab.sh TAG: the pinned-origin guard (translator "pinned_guard" all) against
# no guard ("off"), in one boot, on
# quick.sh's cases and FxMark: kd off; three learning passes with the guard; then kd on
# with it, without it, with it again. One run per point.
T=${1:?tag}
R=$(cd "$(dirname "$0")" && pwd)/..
. $R/final-20261121-64cpu/set.sh
export WORKERS="${QK_WORKERS:-8 32 64}" NS="${QK_WORKERS:-8 32 64}" DUR=6 WIS_S=6 WIS_TESTS="mmap1 brk1 lock1"
export ALLOW="api torture mm lkp paper grid" KD_ALLOW=/root/allow_gab.txt KD_STATE=/root/kds_gab.json
export ONLY='^(pbe-ctl|vms-small-allocs|vms-mmap-pread-rand-mt|fsm1d-tmpfs)$'
O=/root/gab; mkdir -p $O
AL=/root/host_fs/kdlock/bench/allow
for a in $ALLOW; do cat $AL/$a.txt; done > $KD_ALLOW
echo '{"pinned_guard": "off"}' > /root/guard_off.json
check() {
	local i
	for i in $(seq 150); do pgrep -f "[k]d_daemon.py" > /dev/null || break; sleep 2; done
	echo "$1 $(date +%T) | $(python3 /root/host_fs/kdlock/bench/vm/pcpu.py obj_stock memcg_stock 2>&1 | sed -E 's/: acquired set on ([0-9]+) of [0-9]+ CPUs:/ \1/' | tr '\n' ' ')| $(awk '$1~/^(delegated|handback|hb_frontier|hb_pinned|hb_miss|hb_region|done_in_region)$/{printf "%s %s ", $1, $2}' /sys/kernel/debug/kdlock_stats) | complaints $(dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU')" >> $O/$T.txt
}
pass() {	# pass MODE TAG
	bash $R/appgrid-20261118-64cpu/app_grid.sh $1 $2 wis fxmark > $O/$2-wis.out 2>&1; check "$2 wis"
	bash $R/paper-apps-20261120-64cpu/cases.sh $1 $2 perfb vms vms2 fsdir > $O/$2-cases.out 2>&1; check "$2 cases"
}
check "$T start $(uname -r)"
pass off $T-off
rm -f $KD_STATE
for i in 1 2 3; do pass on $T-learn$i; done
pass on $T-guard
KD_DAEMON_ARGS="--config /root/guard_off.json" pass on $T-noguard
pass on $T-guard2
echo "GAB_DONE $(date +%F_%T)" >> $O/$T.txt
