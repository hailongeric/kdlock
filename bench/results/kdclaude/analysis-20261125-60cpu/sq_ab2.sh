#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# sq_ab2.sh TAG: SQLite readers on kdall41, after sq_dive.sh.
# 1. kd off, 60 processes, perf call graphs into the lock wait paths: which
#    spinlocks the readers wait for besides the file-lock list.
# 2. Delegation, the daemon with servers_on.sh's state and allow lists; the
#    spinlock entry rule as core parameters, two rounds in alternating
#    order: base (depth 6, 3 samples in a row), streak1 (depth 6, first
#    sample), enter4 (depth 4, 3 samples), e4s1 (depth 4, first sample); at
#    16 32 48 60 processes. The full kdlock_stats difference per point.
T=${1:?tag}
S=/root/host_fs/kdlock/bench; X=$S/results/kdclaude/realapps-20261124-60cpu
O=/root/sqd; mkdir -p $O; ST=/sys/kernel/debug/kdlock_stats; P=/sys/module/kernel/parameters
snap() { grep -v "^#" $ST > $1; }
diffst() { paste $1 $2 | awk '{d=$4-$2; if (d) printf "%s %d ", $1, d}'; }
SYMS=kd_q_lock_slow,kd_q_lock_plain,kd_wait_spin,kd_wait_sleepable,kd_rwsem_spin_for,kd_mutex_sleep
echo "$T start $(uname -r) $(date +%T) delegation $(grep -m1 ^delegation $ST | awk '{print $2}')" >> $O/$T.txt
# 1. kd off profile
( SV_APPS=sqlite SV_WORKERS=60 SV_S=12 bash $X/servers.sh off $T-prof > /dev/null 2>&1 ) & p=$!
sleep 5
perf record -a -g -F 499 -o $O/p.data -- sleep 4 > /dev/null 2>&1
wait $p
perf report -i $O/p.data --no-children --sort sym --stdio -g none 2>/dev/null | grep -E "^ +[0-9]" | head -30 > $O/$T-off60.txt
perf report -i $O/p.data --no-children --sort sym --stdio -g caller,1,callee,function,percent --max-stack 12 -S $SYMS 2>/dev/null |
	grep -v "^#" | grep . | head -200 > $O/$T-off60.callers.txt
rm -f $O/p.data
# 2. entry rule A/B
(cd /root/host_fs/kdlock/jit || exit 1; setsid nohup /root/kdvenv/bin/python -u kd_daemon.py --state /root/kds_sv.json \
	--allow /root/allow_sv.txt -v > $O/$T-kdd.log 2>&1 < /dev/null & echo $! > $O/kdd.pid)
sleep 20
SV_APPS=sqlite SV_WORKERS=60 SV_S=6 bash $X/servers.sh warm $T-warm > /dev/null 2>&1
set_cfg() {
	case $1 in
	base) echo 6 > $P/kd_deleg_enter; echo 3 > $P/kd_deleg_streak;;
	streak1) echo 6 > $P/kd_deleg_enter; echo 1 > $P/kd_deleg_streak;;
	enter4) echo 4 > $P/kd_deleg_enter; echo 3 > $P/kd_deleg_streak;;
	e4s1) echo 4 > $P/kd_deleg_enter; echo 1 > $P/kd_deleg_streak;;
	esac
}
for r in 1 2; do
	[ $r = 1 ] && CFGS="base streak1 enter4 e4s1" || CFGS="e4s1 enter4 streak1 base"
	for c in $CFGS; do
		set_cfg $c
		for n in 16 32 48 60; do
			snap $O/s0
			SV_APPS=sqlite SV_WORKERS=$n bash $X/servers.sh $c-r$r $T > /dev/null 2>&1
			snap $O/s1
			echo "$T $c-r$r sqlite $n $(grep "^$T $c-r$r sqlite $n " /root/real/runs.txt | tail -1 | awk '{print $5}') | $(diffst $O/s0 $O/s1)" >> $O/$T.txt
		done
	done
done
set_cfg base
kill -INT $(cat $O/kdd.pid)
for i in $(seq 90); do pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null || break; sleep 1; done
echo "SQAB2_DONE $T $(date +%T) pcpu $(python3 /root/pcpu.py obj_stock memcg_stock | tr '\n' ' ') daemon left $(pgrep -fc '^/root/kdvenv/bin/python -u kd_daemon.py') complaints $(dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU')" >> $O/$T.txt
