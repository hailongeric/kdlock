#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# batch_mm.sh TAG: mmap1 delegated, 32 threads on one node (1x32) and 16+16
# (2x16), at session lengths kd_batch 1024 4096 16384 65536, two runs each,
# one daemon (the learned state of numa_mm.sh) that published every site
# before the first point. A cost paid once per session (the next
# combiner, often on the other node, fetching what the last session wrote)
# shrinks per section with longer sessions. Each point 14 s, profiled
# 5-9 s (ksample) with the counters around it; .t holds the profile's
# middle (epoch) for the image map.
T=${1:?tag}
B=/root/host_fs/kdlock/bench/vm
O=/root/nm/$T; rm -rf $O; mkdir -p $O
W=/root/appbench/tclocks/will-it-scale
ST=/root/kds_nm.json MAP=$O/image-map.jsonl P=/sys/module/kernel/parameters/kd_batch
pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null && { echo "a daemon is running" > $O/summary.txt; exit 1; }
gcc -O2 -Wall -o /root/ksample $B/ksample.c || exit 1
mountpoint -q /tmp || mount -t tmpfs -o size=10G tmpfs /tmp
stats() { grep -v "^#" /sys/kernel/debug/kdlock_stats; }
B0=$(cat $P)
point() {	# LABEL THREADS N
	local f=$O/$1
	cd $W
	( timeout 90 setarch linux64 -R ./build/mmap1_threads -t $2 -s 14 -n $3 > $f.wis 2>&1 ) &
	sleep 5
	stats > $f.s0
	echo $(( $(date +%s) + 2 )) > $f.t
	/root/ksample -d 4 > $f.samples
	stats > $f.s1
	wait
	cd /
	echo "$1 $(grep -o 'average:[0-9]*' $f.wis | cut -d: -f2) | $(paste $f.s0 $f.s1 | awk '{d=$4-$2; if (d) printf "%s %d ", $1, d}')" >> $O/summary.txt
}
/root/kdvenv/bin/python $B/kd_drop_sites.py /root/nm/*/kdd-*.log /root/kds_*.json >> $O/drops.txt 2>&1
(cd /root/host_fs/kdlock/jit || exit 1; setsid nohup env KD_IMAGE_MAP=$MAP /root/kdvenv/bin/python -u kd_daemon.py \
	--state $ST --allow /root/allow_nm.txt -v > $O/kdd.log 2>&1 < /dev/null & echo $! > $O/kdd.pid)
n=$(python3 -c "import json; print(len(json.load(open('$ST'))['sites']))")
for i in $(seq 300); do [ $(grep -c "instructions," $O/kdd.log) -ge $n ] && break; sleep 1; done
echo "$T $(uname -r): $n sites, published after $i s" >> $O/summary.txt
for r in 1 2; do
	for b in 1024 4096 16384 65536; do
		echo $b > $P
		point b$b-1x32.$r 32 32
		point b$b-2x16.$r 32 64
	done
done
echo $B0 > $P
kill -INT $(cat $O/kdd.pid)
for i in $(seq 90); do pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null || break; sleep 1; done
for f in $O/*.samples; do
	python3 $B/ksample_report.py $f --map $MAP --at $(cat ${f%.samples}.t) --top 600 > ${f%.samples}.report 2>&1
done
echo "BM_DONE $(date +%T) daemon left: $(pgrep -fc '^/root/kdvenv/bin/python -u kd_daemon.py') delegation: $(grep -m1 ^delegation /sys/kernel/debug/kdlock_stats)" >> $O/summary.txt
