#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# era_ab.sh TAG: delegated sessions that keep their node's era
# (kd_rw_era_session 1, kdall41) against the kdall40 behaviour (0), in one
# boot with one daemon (the learned state of numa_mm.sh, all sites
# published first): mmap1 and mmap2 at 1x32, 2x16 and 60, kd off as well,
# two rounds, alternating. From 5 to 9 s of each 14-s point rcu_lat times
# synchronize_rcu() from CPU 63 and the counters are read around it.
T=${1:?tag}
B=/root/host_fs/kdlock/bench/vm
O=/root/nm/$T; rm -rf $O; mkdir -p $O
W=/root/appbench/tclocks/will-it-scale
ST=/root/kds_nm.json E=/sys/module/kernel/parameters/kd_rw_era_session
AL=/root/host_fs/kdlock/bench/allow
for a in api torture mm lkp paper grid; do cat $AL/$a.txt; done > /root/allow_nm.txt
pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null && { echo "a daemon is running" > $O/summary.txt; exit 1; }
gcc -O2 -Wall -o /root/rcu_lat $B/rcu_lat.c || exit 1
mountpoint -q /tmp || mount -t tmpfs -o size=10G tmpfs /tmp
stats() { grep -v "^#" /sys/kernel/debug/kdlock_stats; }
point() {	# LABEL TEST THREADS N
	local f=$O/$1-$2
	cd $W
	( timeout 90 setarch linux64 -R ./build/$2_threads -t $3 -s 14 -n $4 > $f.wis 2>&1 ) &
	sleep 5
	stats > $f.s0
	/root/rcu_lat -d 4 -c 63 > $f.rcu
	stats > $f.s1
	wait
	cd /
	echo "$1 $2 ops $(grep -o 'average:[0-9]*' $f.wis | cut -d: -f2) | $(cat $f.rcu) | $(paste $f.s0 $f.s1 | awk '$1~/^(delegated|sessions|numa_deferred|stop_era|stop_budget|era_gate|era_claim|era_start|parked|handback)$/ {printf "%s %d ", $1, $4-$2}')" >> $O/summary.txt
}
CONFIGS="1x32:32:32 2x16:32:64 60:60:32"
echo "$T $(uname -r) $(date +%T)" >> $O/summary.txt
# kd off: no daemon, delegation off.
for t in mmap1 mmap2; do for c in $CONFIGS; do IFS=: read l n p <<< "$c"; point off-$l $t $n $p; done; done
if [ ! -s $ST ]; then
	(cd /root/host_fs/kdlock/jit || exit 1; setsid nohup /root/kdvenv/bin/python -u kd_daemon.py \
		--state $ST --allow /root/allow_nm.txt -v > $O/kdd-learn.log 2>&1 < /dev/null & echo $! > $O/kdd.pid)
	sleep 5
	for i in 1 2; do for t in mmap1 mmap2; do for c in $CONFIGS; do IFS=: read l n p <<< "$c"
		cd $W; timeout 60 setarch linux64 -R ./build/${t}_threads -t $n -s 8 -n $p > /dev/null 2>&1; cd /
	done; done; done
	kill -INT $(cat $O/kdd.pid)
	for i in $(seq 90); do pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null || break; sleep 1; done
fi
(cd /root/host_fs/kdlock/jit || exit 1; setsid nohup /root/kdvenv/bin/python -u kd_daemon.py \
	--state $ST --allow /root/allow_nm.txt -v > $O/kdd.log 2>&1 < /dev/null & echo $! > $O/kdd.pid)
n=$(python3 -c "import json; print(len(json.load(open('$ST'))['sites']))")
for i in $(seq 300); do [ $(grep -c "instructions," $O/kdd.log) -ge $n ] && break; sleep 1; done
echo "on: $n sites published after $i s" >> $O/summary.txt
for r in 1 2; do
	for e in 1 0; do
		echo $e > $E
		for t in mmap1 mmap2; do for c in $CONFIGS; do IFS=: read l n p <<< "$c"; point era$e-$l.$r $t $n $p; done; done
	done
done
echo 1 > $E
kill -INT $(cat $O/kdd.pid)
for i in $(seq 90); do pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null || break; sleep 1; done
echo "EA_DONE $(date +%T) daemon left: $(pgrep -fc '^/root/kdvenv/bin/python -u kd_daemon.py') $(grep -m1 ^delegation /sys/kernel/debug/kdlock_stats)" >> $O/summary.txt
