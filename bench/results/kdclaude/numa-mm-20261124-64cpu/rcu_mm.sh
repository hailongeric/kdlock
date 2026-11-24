#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# rcu_mm.sh TAG: RCU grace-period latency during mmap1 (32 threads, 1x32
# and 2x16): kd off, then delegated at kd_batch 1024 4096 16384 (one daemon
# with the learned state of numa_mm.sh, all sites published first). From 5
# to 9 s of each 14-s point rcu_lat times synchronize_rcu() from CPU 63
# (no worker there), and /proc/slabinfo of the maple node and VMA caches is
# read around it.
T=${1:?tag}
B=/root/host_fs/kdlock/bench/vm
O=/root/nm/$T; rm -rf $O; mkdir -p $O
W=/root/appbench/tclocks/will-it-scale
ST=/root/kds_nm.json P=/sys/module/kernel/parameters/kd_batch
pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null && { echo "a daemon is running" > $O/summary.txt; exit 1; }
grep -q "^delegation 0" /sys/kernel/debug/kdlock_stats || { echo "delegation is on" > $O/summary.txt; exit 1; }
gcc -O2 -Wall -o /root/rcu_lat $B/rcu_lat.c || exit 1
mountpoint -q /tmp || mount -t tmpfs -o size=10G tmpfs /tmp
stats() { grep -v "^#" /sys/kernel/debug/kdlock_stats; }
slab() { awk '$1=="maple_node" || $1=="vm_area_struct" {printf "%s %s/%s ", $1, $2, $3}' /proc/slabinfo; }
B0=$(cat $P)
point() {	# LABEL THREADS N
	local f=$O/$1
	cd $W
	( timeout 90 setarch linux64 -R ./build/mmap1_threads -t $2 -s 14 -n $3 > $f.wis 2>&1 ) &
	sleep 5
	stats > $f.s0
	local s0=$(slab)
	/root/rcu_lat -d 4 -c 63 > $f.rcu
	local s1=$(slab)
	stats > $f.s1
	wait
	cd /
	echo "$1 ops $(grep -o 'average:[0-9]*' $f.wis | cut -d: -f2) | $(cat $f.rcu) | slab active/total before $s0 after $s1 | $(paste $f.s0 $f.s1 | awk '$1~/^(delegated|sessions|numa_deferred|parked|era_gate)$/ {printf "%s %d ", $1, $4-$2}')" >> $O/summary.txt
}
echo "$T $(uname -r) $(date +%T)" >> $O/summary.txt
point idle-cpu63 1 32
for r in 1 2; do point off-1x32.$r 32 32; point off-2x16.$r 32 64; done
/root/kdvenv/bin/python $B/kd_drop_sites.py /root/nm/*/kdd-*.log /root/kds_*.json >> $O/drops.txt 2>&1
(cd /root/host_fs/kdlock/jit || exit 1; setsid nohup /root/kdvenv/bin/python -u kd_daemon.py \
	--state $ST --allow /root/allow_nm.txt -v > $O/kdd.log 2>&1 < /dev/null & echo $! > $O/kdd.pid)
n=$(python3 -c "import json; print(len(json.load(open('$ST'))['sites']))")
for i in $(seq 300); do [ $(grep -c "instructions," $O/kdd.log) -ge $n ] && break; sleep 1; done
for r in 1 2; do
	for b in 1024 4096 16384; do
		echo $b > $P
		point on-b$b-1x32.$r 32 32
		point on-b$b-2x16.$r 32 64
	done
done
echo $B0 > $P
kill -INT $(cat $O/kdd.pid)
for i in $(seq 90); do pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null || break; sleep 1; done
echo "RM_DONE $(date +%T) daemon left: $(pgrep -fc '^/root/kdvenv/bin/python -u kd_daemon.py') $(grep -m1 ^delegation /sys/kernel/debug/kdlock_stats)" >> $O/summary.txt
