#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# metis_kd.sh TAG: Metis wrmem on kdall44 (fresh boot), every lock user
# allowed (bench/allow/all.txt; the daemon's automatic deny list on).
#   off       no daemon: wall time at 1 (once), 8, 16, 32, 48, 64, two rounds
#   discover  a daemon with an empty allow list, one run at 64: the sites it
#             refuses are the contended lock users (discover.txt)
#   learn     one daemon (new state, allow all, -v, image map) for the rest:
#             12 runs at 64, 2 at 32, 2 at 64 (about 2 min of load), every kdlock_stats counter per run
#   on        the same daemon: 8 ... 64, two rounds, counters per run
#   sample    the same daemon: one run at 64 with ksample (no side-band
#             events, so delegation is left alone) over 3 s, counters around
# summary.txt: one line per run, "TAG STEP N SECONDS exit=S | counter
# deltas"; kdd.log: the daemon (misses, handbacks with their exit codes,
# switch-offs, denials); per-CPU lock bytes after each step.
T=${1:?tag}
B=/root/host_fs/kdlock/bench; J=/root/host_fs/kdlock/jit
O=/root/metis/$T; mkdir -p $O
M=/root/appbench/ivm/metis
ST=/root/kds_metis.json MAP=$O/image-map.jsonl
stats() { grep -v "^#" /sys/kernel/debug/kdlock_stats; }
complaints() { dmesg | grep -ciE "BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU"; }
pc() { echo "$T pcpu $1 $(python3 $B/vm/pcpu.py obj_stock memcg_stock 2>&1 | tr '\n' ' ')" >> $O/summary.txt; }
d_start() {	# d_start ALLOWFILE STATE LOG
	pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null && { echo "a daemon is running" >> $O/summary.txt; exit 1; }
	(cd $J || exit 1; setsid nohup env KD_IMAGE_MAP=$MAP /root/kdvenv/bin/python -u kd_daemon.py \
		--state "$2" --allow "$1" -v > "$3" 2>&1 < /dev/null & echo $! > $O/kdd.pid)
	sleep 8
}
d_stop() {
	kill -INT $(cat $O/kdd.pid)
	for i in $(seq 120); do pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null || break; sleep 1; done
}
point() {	# point STEP N: one wrmem run with the counters around it
	local t0 t1 ok
	stats > $O/s0
	cd $M; t0=$(date +%s.%N)
	timeout 1200 taskset -c 0-$(($2 - 1)) ./obj/app/wrmem -p $2 > $O/out-$1-$2.txt 2>&1; ok=$?
	t1=$(date +%s.%N); cd /
	stats > $O/s1
	echo "$T $1 $2 $(awk -v a=$t0 -v b=$t1 'BEGIN {printf "%.3f", b - a}') exit=$ok | $(paste $O/s0 $O/s1 | awk '{d=$4-$2; if (d) printf "%s %d ", $1, d}')" >> $O/summary.txt
}
gcc -O2 -Wall -o /root/ksample $B/vm/ksample.c || exit 1
c0=$(complaints)
echo "$T start $(uname -r) $(date +%T) kd_batch $(cat /sys/module/kernel/parameters/kd_batch)" >> $O/summary.txt
pc start
point off 1
for r in 1 2; do for n in 8 16 32 48 64; do point off $n; done; done
pc after-off
echo "# empty: refuse every site" > $O/empty.allow
d_start $O/empty.allow "" $O/kdd-discover.log
point discover 64
d_stop
sed -n '/^refused/,$p' $O/kdd-discover.log > $O/discover.txt
rm -f $ST
d_start $B/allow/all.txt $ST $O/kdd.log
for i in $(seq 12); do point learn 64; done
for i in 1 2; do point learn 32; done
for i in 1 2; do point learn 64; done
pc after-learn
point on 1
for r in 1 2; do for n in 8 16 32 48 64; do point on $n; done; done
pc after-on
stats > $O/s0
cd $M; (timeout 1200 taskset -c 0-63 ./obj/app/wrmem -p 64 > $O/out-sample.txt 2>&1) &
sleep 1.5
echo $(( $(date +%s) + 1 )) > $O/sample.t
/root/ksample -d 3 > $O/sample.samples
stats > $O/s1
wait; cd /
echo "$T sample 64 - | $(paste $O/s0 $O/s1 | awk '{d=$4-$2; if (d) printf "%s %d ", $1, d}')" >> $O/summary.txt
d_stop
python3 $B/vm/ksample_report.py $O/sample.samples --map $MAP --at $(cat $O/sample.t) --top 300 > $O/sample.report 2>&1
pc end
echo "$T done $(date +%T) complaints $(( $(complaints) - c0 )) daemon left $(pgrep -fc '^/root/kdvenv/bin/python -u kd_daemon.py')" >> $O/summary.txt
echo METIS_KD_DONE >> $O/summary.txt
