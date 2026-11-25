#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# sq_dive.sh TAG: SQLite readers (servers.sh sqlite) on kdall41 with
# delegation, the full kdlock_stats difference per point and a ksample
# profile at 60 processes attributed to the copies (--image-map). The daemon
# uses the state learned by servers_on.sh (/root/kds_sv.json) and its allow
# lists; one warm-up pass. Per-CPU lock bytes before and after.
T=${1:?tag}
S=/root/host_fs/kdlock/bench; X=$S/results/kdclaude/realapps-20261124-60cpu
O=/root/sqd; mkdir -p $O; ST=/sys/kernel/debug/kdlock_stats
snap() { grep -v "^#" $ST > $1; }
diffst() { paste $1 $2 | awk '{d=$4-$2; if (d) printf "%s %d ", $1, d}'; }
echo "$T start $(uname -r) $(date +%T) pcpu $(python3 /root/pcpu.py obj_stock memcg_stock | tr '\n' ' ')" >> $O/$T.txt
(cd /root/host_fs/kdlock/jit || exit 1; setsid nohup /root/kdvenv/bin/python -u kd_daemon.py --state /root/kds_sv.json \
	--allow /root/allow_sv.txt --image-map $O/$T-map.json -v > $O/$T-kdd.log 2>&1 < /dev/null & echo $! > $O/kdd.pid)
sleep 20
SV_APPS=sqlite SV_WORKERS=60 SV_S=6 bash $X/servers.sh warm $T-warm > /dev/null 2>&1
for n in ${SQ_WORKERS:-8 16 32 48 60}; do
	snap $O/s0
	if [ $n = 60 ]; then
		SV_APPS=sqlite SV_WORKERS=$n KSAMPLE=60 bash $X/servers.sh on $T > /dev/null 2>&1
	else
		SV_APPS=sqlite SV_WORKERS=$n bash $X/servers.sh on $T > /dev/null 2>&1
	fi
	snap $O/s1
	echo "$T sqlite $n $(grep "^$T on sqlite $n " /root/real/runs.txt | tail -1 | awk '{print $5}') | $(diffst $O/s0 $O/s1)" >> $O/$T.txt
done
# In-boot A/B of the spinlock mode rules at 32 48 60 processes (sysfs
# core parameters, restored afterwards): leave delegation only on an empty
# queue (kd_deleg_exit 1), enter at depth 4 on the first sample, no NUMA
# order inside a session; the defaults again at the end.
P=/sys/module/kernel/parameters
cfg() { echo "$T cfg $1 exit $(cat $P/kd_deleg_exit) enter $(cat $P/kd_deleg_enter) streak $(cat $P/kd_deleg_streak) numa $(cat $P/kd_numa)" >> $O/$T.txt; }
ab() {	# NAME
	cfg $1
	for n in 32 48 60; do
		snap $O/s0
		SV_APPS=sqlite SV_WORKERS=$n bash $X/servers.sh $1 $T > /dev/null 2>&1
		snap $O/s1
		echo "$T $1 sqlite $n $(grep "^$T $1 sqlite $n " /root/real/runs.txt | tail -1 | awk '{print $5}') | $(diffst $O/s0 $O/s1)" >> $O/$T.txt
	done
}
ab base1
echo 1 > $P/kd_deleg_exit; ab exit1; echo 2 > $P/kd_deleg_exit
echo 4 > $P/kd_deleg_enter; echo 1 > $P/kd_deleg_streak; ab enter4; echo 6 > $P/kd_deleg_enter; echo 3 > $P/kd_deleg_streak
echo 0 > $P/kd_numa; ab numa0; echo 1 > $P/kd_numa
ab base2
python3 $S/vm/ksample_report.py /root/real/prof/$T-on-sqlite-60.samples --map $O/$T-map.json --top 40 > $O/$T-prof60.txt 2>&1
kill -INT $(cat $O/kdd.pid)
for i in $(seq 90); do pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null || break; sleep 1; done
echo "SQD_DONE $T $(date +%T) pcpu $(python3 /root/pcpu.py obj_stock memcg_stock | tr '\n' ' ') daemon left $(pgrep -fc '^/root/kdvenv/bin/python -u kd_daemon.py') complaints $(dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU')" >> $O/$T.txt
