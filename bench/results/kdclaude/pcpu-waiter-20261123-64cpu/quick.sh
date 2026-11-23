#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# quick.sh TAG: a short look at a kernel with kd_pcpu_waiter: mmap1, brk1,
# lock1, epoll ctl and small-allocs at 8, 32 and 64 workers, kd off, one
# learning pass (QK_LEARN), kd on (per value of QK_PARAM if given); counters, per-CPU lock bytes and complaints after
# each step (/root/qk/TAG.txt). One run per point.
T=${1:?tag}
R=$(cd "$(dirname "$0")" && pwd)/..
. $R/final-20261121-64cpu/set.sh
export WORKERS="${QK_WORKERS:-8 32 64}" NS="${QK_WORKERS:-8 32 64}" DUR=6 WIS_S=6 WIS_TESTS="mmap1 brk1 lock1"
export ALLOW="api torture mm lkp paper grid" KD_ALLOW=/root/allow_qk.txt KD_STATE=/root/kds_qk.json
export ONLY='^(pbe-ctl|vms-small-allocs)$'
O=/root/qk; mkdir -p $O
AL=/root/host_fs/kdlock/bench/allow
for a in $ALLOW; do cat $AL/$a.txt; done > $KD_ALLOW
P=/sys/module/kernel/parameters
check() {
	local i
	for i in $(seq 150); do pgrep -f "[k]d_daemon.py" > /dev/null || break; sleep 2; done
	echo "$1 $(date +%T) | $(python3 /root/host_fs/kdlock/bench/vm/pcpu.py obj_stock memcg_stock 2>&1 | sed -E 's/: acquired set on ([0-9]+) of [0-9]+ CPUs:/ \1/' | tr '\n' ' ')| $(awk '$1~/^(delegated|handback|hb_frontier|hb_miss|hb_acquire|hb_region|done_in_region|stop_ctx|sessions)$/{printf "%s %s ", $1, $2}' /sys/kernel/debug/kdlock_stats) | complaints $(dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING')" >> $O/$T.txt
}
pass() {	# pass MODE TAG
	bash $R/appgrid-20261118-64cpu/app_grid.sh $1 $2 wis > $O/$2-$1-wis.out 2>&1; check "$2 $1 wis"
	bash $R/paper-apps-20261120-64cpu/cases.sh $1 $2 perfb vms > $O/$2-$1-cases.out 2>&1; check "$2 $1 cases"
}
echo "kernel $(uname -r) pcpu_waiter $(cat $P/kd_pcpu_waiter 2>/dev/null) frozen_nest $(cat $P/kd_frozen_nest 2>/dev/null)" >> $O/$T.txt
check "$T start"
pass off $T-off
rm -f $KD_STATE
for i in $(seq ${QK_LEARN:-1}); do pass on $T-learn$i; done
if [ -n "$QK_PARAM" ]; then
	# QK_PARAM=name, QK_VALUES="a b": one measured pass per value of the
	# kernel parameter, in this boot.
	for v in $QK_VALUES; do
		echo $v > $P/$QK_PARAM
		pass on $T-on-$QK_PARAM$v
	done
else
	pass on $T-on
fi
echo "QK_DONE $(date +%F_%T)" >> $O/$T.txt
