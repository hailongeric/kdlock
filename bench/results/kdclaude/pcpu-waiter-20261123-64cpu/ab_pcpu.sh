#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# ab_pcpu.sh TAG: the per-CPU allow list (translator "pcpu_allow") against
# no list ("*", every per-CPU variable allowed as before), in one boot, on
# quick.sh's cases: kd off; three learning passes with the list; then kd on
# with the list, without it, with it again. One run per point.
T=${1:?tag}
R=$(cd "$(dirname "$0")" && pwd)/..
. $R/final-20261121-64cpu/set.sh
export WORKERS="${QK_WORKERS:-8 32 64}" NS="${QK_WORKERS:-8 32 64}" DUR=6 WIS_S=6 WIS_TESTS="mmap1 brk1 lock1"
export ALLOW="api torture mm lkp paper grid" KD_ALLOW=/root/allow_ab.txt KD_STATE=/root/kds_ab.json
export ONLY='^(pbe-ctl|vms-small-allocs)$'
O=/root/ab; mkdir -p $O
AL=/root/host_fs/kdlock/bench/allow
for a in $ALLOW; do cat $AL/$a.txt; done > $KD_ALLOW
echo '{"pcpu_allow": ["*"]}' > /root/pcpu_all.json
check() {
	local i
	for i in $(seq 150); do pgrep -f "[k]d_daemon.py" > /dev/null || break; sleep 2; done
	echo "$1 $(date +%T) | $(python3 /root/host_fs/kdlock/bench/vm/pcpu.py obj_stock memcg_stock 2>&1 | sed -E 's/: acquired set on ([0-9]+) of [0-9]+ CPUs:/ \1/' | tr '\n' ' ')| $(awk '$1~/^(delegated|handback|hb_frontier|hb_miss|hb_region|done_in_region)$/{printf "%s %s ", $1, $2}' /sys/kernel/debug/kdlock_stats) | complaints $(dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU')" >> $O/$T.txt
}
pass() {	# pass MODE TAG
	bash $R/appgrid-20261118-64cpu/app_grid.sh $1 $2 wis > $O/$2-wis.out 2>&1; check "$2 wis"
	bash $R/paper-apps-20261120-64cpu/cases.sh $1 $2 perfb vms > $O/$2-cases.out 2>&1; check "$2 cases"
}
check "$T start $(uname -r)"
pass off $T-off
rm -f $KD_STATE
for i in 1 2 3; do pass on $T-learn$i; done
pass on $T-list
KD_DAEMON_ARGS="--config /root/pcpu_all.json" pass on $T-all
pass on $T-list2
echo "AB_DONE $(date +%F_%T)" >> $O/$T.txt
