#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# rule_sweep.sh: the delegation rule's thresholds, changed at run time, on
# the cases that delegate at few workers: mmap1, mmap2, brk1, lock1, epoll
# ctl, small-allocs at 4-64 workers, allow lists, the converged state of
# allow_all.sh (/root/kds_lists.json). One pass without the daemon (tag
# sw-off), then one per setting "enter enter_sleep streak" (tag
# sw-E-S-K): kd_deleg_enter (spin class depth), kd_deleg_enter_sleep
# (mutex and rwsem depth), kd_deleg_streak (samples in a row).
S=$(cd "$(dirname "$0")" && pwd); R=$S/..
. $S/set.sh
P=/sys/module/kernel/parameters
O=/root/swres; mkdir -p $O
W="${SW_WORKERS:-4 8 16 32 64}"
export WORKERS="$W" NS="$W" WIS_TESTS="mmap1 mmap2 brk1 lock1"
export ALLOW="api torture mm lkp paper grid" KD_ALLOW=/root/allow_lists.txt KD_STATE=/root/kds_lists.json
AL=/root/host_fs/kdlock/bench/allow
for a in $ALLOW; do cat $AL/$a.txt; done > $KD_ALLOW
one() {	# one MODE TAG
	local i
	bash $R/appgrid-20261118-64cpu/app_grid.sh $1 $2 wis > $O/$2-wis.out 2>&1
	ONLY='^(pbe-ctl|vms-small-allocs)$' bash $R/paper-apps-20261120-64cpu/cases.sh $1 $2 perfb vms > $O/$2-cases.out 2>&1
	for i in $(seq 150); do pgrep -f "[k]d_daemon.py" > /dev/null || break; sleep 2; done
	echo "$2 $(date +%T) enter $(cat $P/kd_deleg_enter) sleep $(cat $P/kd_deleg_enter_sleep) streak $(cat $P/kd_deleg_streak) | $(python3 /root/host_fs/kdlock/bench/vm/pcpu.py obj_stock memcg_stock 2>&1 | grep -c 'on 0 of') of 2 clean | complaints $(dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall')" >> $O/sweep.txt
}
one off sw-off
for s in ${SW_SETTINGS:-"6 6 3" "6 4 3" "6 3 3" "6 2 3" "4 3 3" "5 3 1"}; do
	set -- $s
	echo $1 > $P/kd_deleg_enter; echo $2 > $P/kd_deleg_enter_sleep; echo $3 > $P/kd_deleg_streak
	one on sw-$1-$2-$3
done
echo 6 > $P/kd_deleg_enter; echo 6 > $P/kd_deleg_enter_sleep; echo 3 > $P/kd_deleg_streak
echo "SW_DONE $(date +%F_%T)" >> $O/sweep.txt
