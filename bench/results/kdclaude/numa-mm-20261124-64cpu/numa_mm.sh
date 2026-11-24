#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# numa_mm.sh TAG: why delegation of the mmap lock gains on one node and not
# across nodes. will-it-scale mmap1 and mmap2 (threads) at three placements:
#   1x32  32 threads on node 0 (-n 32: CPUs 0-31)
#   2x16  32 threads, 16 per node (-n 64: CPUs 0-15 and 32-47)
#   60    60 threads (CPUs 0-59: 32 + 28)
# kd off (no daemon), then two learning passes, then kd on with one daemon
# that has published every learned site before the first point (sites of
# earlier daemons dropped first) and writes the image map. Each point runs
# 14 s; from 5 to 9 s ksample profiles all CPUs (no side-band events, so
# delegation is undisturbed) and the kd counters are read around it.
# Output /root/nm/TAG: summary.txt, per point .wis .s0 .s1 .samples .report,
# /proc/vmstat page counters (.v0 .v1) and slabinfo of the VMA and maple
# node caches (.slab0 .slab1) around the profile. NM_LEARN=0 reuses the
# learned state of an earlier run in this boot. NM_REPS (default 2): runs
# of each measured point; labels get .1, .2.
T=${1:?tag}
B=/root/host_fs/kdlock/bench/vm
O=/root/nm/$T; rm -rf $O; mkdir -p $O
W=/root/appbench/tclocks/will-it-scale
AL=/root/host_fs/kdlock/bench/allow
for a in api torture mm lkp paper grid; do cat $AL/$a.txt; done > /root/allow_nm.txt
ST=/root/kds_nm.json MAP=$O/image-map.jsonl
gcc -O2 -Wall -o /root/ksample $B/ksample.c || exit 1
mountpoint -q /tmp || mount -t tmpfs -o size=10G tmpfs /tmp
stats() { grep -v "^#" /sys/kernel/debug/kdlock_stats; }
CONFIGS="1x32:32:32 2x16:32:64 60:60:32"
point() {	# MODE TEST LABEL THREADS N SECONDS PROFILE
	local f=$O/$1-$3-$2
	cd $W
	( timeout 90 setarch linux64 -R ./build/$2_threads -t $4 -s $6 -n $5 > $f.wis 2>&1 ) &
	if [ $7 = 1 ]; then
		sleep 5
		stats > $f.s0
		grep -E "^(pgalloc_normal|pgfree|numa_hit|numa_miss|numa_foreign|numa_local|numa_other) " /proc/vmstat > $f.v0
		grep -E "^(vm_area_struct|maple_node) " /proc/slabinfo > $f.slab0
		/root/ksample -d 4 > $f.samples
		grep -E "^(pgalloc_normal|pgfree|numa_hit|numa_miss|numa_foreign|numa_local|numa_other) " /proc/vmstat > $f.v1
		grep -E "^(vm_area_struct|maple_node) " /proc/slabinfo > $f.slab1
		stats > $f.s1
	fi
	wait
	cd /
	[ $7 = 1 ] || return
	python3 $B/ksample_report.py $f.samples --map $MAP > $f.report 2>&1
	echo "$1 $3 $2 $(grep '^average' $f.wis | cut -d: -f2 | tr -d ' ') | $(paste $f.s0 $f.s1 | awk '{d=$4-$2; if (d) printf "%s %d ", $1, d}')| vmstat $(paste $f.v0 $f.v1 | awk '{printf "%s %d ", $1, $4-$2}')" >> $O/summary.txt
}
daemon() {	# STATE-ONLY|MAP
	(cd /root/host_fs/kdlock/jit || exit 1; setsid nohup env KD_IMAGE_MAP=$1 /root/kdvenv/bin/python -u kd_daemon.py \
		--state $ST --allow /root/allow_nm.txt -v > $O/kdd-$2.log 2>&1 < /dev/null & echo $! > $O/kdd.pid)
}
stop() {	# and make sure no daemon is left (pid files of "cd && cmd &" were wrong until nm3)
	kill -INT $(cat $O/kdd.pid)
	for i in $(seq 90); do pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null || break; sleep 1; done
	pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null && { echo "a daemon did not stop" >> $O/summary.txt; exit 1; }
	grep -q "^delegation 0" /sys/kernel/debug/kdlock_stats || { echo "delegation still on" >> $O/summary.txt; exit 1; }
}
drop() {
	/root/kdvenv/bin/python $B/kd_drop_sites.py /root/appgrid/kdd-*.log /root/plainprof/kdd-*.log \
		/root/tr/kdd-*.log /root/nm/*/kdd-*.log /root/kds_*.json >> $O/drops.txt 2>&1
}
pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null && { echo "a daemon is running" > $O/summary.txt; exit 1; }
grep -q "^delegation 0" /sys/kernel/debug/kdlock_stats || { echo "delegation is on" > $O/summary.txt; exit 1; }
echo "$T $(uname -r) $(date +%T)" >> $O/summary.txt
R=${NM_REPS:-2}
for r in $(seq $R); do for t in mmap1 mmap2; do for c in $CONFIGS; do IFS=: read l n p <<< "$c"; point off $t $l.$r $n $p 14 1; done; done; done
drop
if [ "${NM_LEARN:-1}" = 1 ]; then
	rm -f $ST
	daemon "" learn
	sleep 5
	for i in 1 2; do for t in mmap1 mmap2; do for c in $CONFIGS; do IFS=: read l n p <<< "$c"; point learn $t $l $n $p 8 0; done; done; done
	stop
	drop
fi
daemon $MAP on
n=$(python3 -c "import json; print(len(json.load(open('$ST'))['sites']))")
for i in $(seq 300); do [ $(grep -c "instructions," $O/kdd-on.log) -ge $n ] && break; sleep 1; done
echo "on: $n sites, $(grep -c 'instructions,' $O/kdd-on.log) published after $i s" >> $O/summary.txt
for r in $(seq $R); do for t in mmap1 mmap2; do for c in $CONFIGS; do IFS=: read l n p <<< "$c"; point on $t $l.$r $n $p 14 1; done; done; done
stop
echo "NM_DONE $(date +%T)" >> $O/summary.txt
