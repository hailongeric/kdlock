#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# repair_check.sh: provoke the obj_stock case of README section 3a and see
# the kernel repair it (kdall31, kd_lockbyte_repair()). The daemon never
# learns obj_cgroup_release (KD_SKIP_TARGET), so drain_obj_stock's call of
# it stays a handback inside the obj_stock region; memory cgroups are made
# and removed all the time, so that object cgroups die in the stocks; the
# file read through mmap (__filemap_add_folio, the case that left the byte
# twice) runs at 64 workers meanwhile. After each run:
# /root/rpres/checks.txt: bytes, counters (pcpu_repair), "cleared" lines.
S=$(cd "$(dirname "$0")" && pwd); R=$S/..
. $S/set.sh
O=/root/rpres; mkdir -p $O
export ALLOW="api torture mm lkp paper grid" KD_ALLOW=/root/allow_rp.txt KD_STATE=/root/kds_rp.json
export KD_SKIP_TARGET=obj_cgroup_release
AL=/root/host_fs/kdlock/bench/allow
for a in $ALLOW; do cat $AL/$a.txt; done > $KD_ALLOW
rm -f $KD_STATE
C=/sys/fs/cgroup
grep -qw memory $C/cgroup.subtree_control || echo +memory > $C/cgroup.subtree_control
check() {
	local i
	for i in $(seq 150); do pgrep -f "[k]d_daemon.py" > /dev/null || break; sleep 2; done
	echo "$1 $(date +%T) | $(python3 /root/host_fs/kdlock/bench/vm/pcpu.py obj_stock memcg_stock 2>&1 | sed -E 's/: acquired set on ([0-9]+) of [0-9]+ CPUs:/ \1/' | tr '\n' ' ')| $(awk '$1=="delegated"||$1=="handback"||$1=="hb_region"||$1=="pcpu_repair"||$1=="done_in_region"{printf "%s %s ", $1, $2}' /sys/kernel/debug/kdlock_stats) | cleared $(dmesg | grep -c 'kdlock: cleared') | complaints $(dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall')" >> $O/checks.txt
}
churn() {	# churn ID: cgroups that live a moment, with accounted allocations on every CPU
	local i=0 g
	while [ ! -e $O/stop ]; do
		g=$C/kdrp$1-$i; mkdir $g 2>/dev/null || { i=$((i+1)); continue; }
		sh -c "echo \$\$ > $g/cgroup.procs; for c in \$(seq 0 63); do taskset -c \$c sh -c 'ls -R /usr/lib/python3* > /dev/null 2>&1; cat /proc/meminfo > /dev/null' & done; wait"
		rmdir $g 2>/dev/null
		i=$((i+1))
	done
}
check "start $(uname -r)"
rm -f $O/stop
for k in 1 2 3 4; do churn $k & done
for t in rp1 rp2 rp3 rp4 rp5 rp6; do
	ONLY='^vms-mmap-pread-rand-mt$' NS="32 64 64" DUR=30 \
		bash $R/paper-apps-20261120-64cpu/cases.sh on $t vms2 > $O/$t.out 2>&1
	check "$t"
done
touch $O/stop; wait
for g in $C/kdrp*; do rmdir $g 2>/dev/null; done
check "end"
echo "RP_DONE $(date +%F_%T)" >> $O/checks.txt
