#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# metis_ab.sh TAG: where kd on loses at 64 workers (kdall44, fresh boot).
# In m1 kd on took 7.5 s at 64 workers against 6.0 s off, with nothing
# delegated (every section of the one site handed back), and was level at
# 16-48 workers. Steps, wrmem at 64 workers on CPUs 0-63 and at 63 workers
# on CPUs 0-62, three runs each:
#   off       no daemon
#   on        the daemon (allow all, the learned state of m1 copied) pinned
#             to CPU 63; its CPU time per run recorded
#   images    the daemon stopped: its images stay loaded, the kernel still
#             offers, hands back and switches the site off and on, but
#             nothing is rebuilt
# Then the disassembly around the handback (dis.sh) and the source of
# __vma_start_exclude_readers. Output /root/metis/TAG.
T=${1:?tag}
B=/root/host_fs/kdlock/bench; J=/root/host_fs/kdlock/jit; S=$(cd "$(dirname "$0")" && pwd)
O=/root/metis/$T; mkdir -p $O
M=/root/appbench/ivm/metis
ST=/root/kds_metis_ab.json
stats() { grep -v "^#" /sys/kernel/debug/kdlock_stats; }
complaints() { dmesg | grep -ciE "BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU"; }
dcpu() { [ -f $O/kdd.pid ] && awk '{print $14 + $15}' /proc/$(cat $O/kdd.pid)/stat 2>/dev/null || echo 0; }
point() {	# point STEP N: one wrmem run on CPUs 0..N-1, counters and daemon CPU ticks around it
	local t0 t1 ok c0 c1
	stats > $O/s0; c0=$(dcpu)
	cd $M; t0=$(date +%s.%N)
	timeout 1200 taskset -c 0-$(($2 - 1)) ./obj/app/wrmem -p $2 > $O/out-$1-$2.txt 2>&1; ok=$?
	t1=$(date +%s.%N); cd /
	stats > $O/s1; c1=$(dcpu)
	echo "$T $1 $2 $(awk -v a=$t0 -v b=$t1 'BEGIN {printf "%.3f", b - a}') exit=$ok daemon_ticks $((c1 - c0)) | $(paste $O/s0 $O/s1 | awk '{d=$4-$2; if (d) printf "%s %d ", $1, d}')" >> $O/summary.txt
}
c0=$(complaints)
echo "$T start $(uname -r) $(date +%T)" >> $O/summary.txt
for i in 1 2 3; do point off 64; point off 63; done
cp /root/kds_metis.json $ST
(cd $J || exit 1; setsid nohup taskset -c 63 /root/kdvenv/bin/python -u kd_daemon.py \
	--state $ST --allow $B/allow/all.txt -v > $O/kdd.log 2>&1 < /dev/null & echo $! > $O/kdd.pid)
sleep 8
point warm 64
for i in $(seq 60); do grep -q "instructions," $O/kdd.log && break; sleep 1; done
for i in 1 2 3; do point on 64; point on 63; done
kill -INT $(cat $O/kdd.pid)
for i in $(seq 120); do pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null || break; sleep 1; done
rm -f $O/kdd.pid
for i in 1 2 3; do point images 64; point images 63; done
echo "$T pcpu $(python3 $B/vm/pcpu.py obj_stock memcg_stock 2>&1 | tr '\n' ' ')" >> $O/summary.txt
bash $B/vm/dis.sh __vma_start_exclude_readers 0x0 0x120 > $O/dis.txt 2>&1
for f in mm/mmap_lock.c include/linux/mmap_lock.h; do
	grep -n "__vma_start_exclude_readers\|__vma_enter_locked\|__vma_start_write" -A40 /mnt/kdlock-builds/kda/src/$f 2>/dev/null | head -150 > $O/src-$(basename $f).txt
done
python3 $S/symsites.py $O/kdd.log /boot/System.map-$(uname -r) > $O/sites.txt 2>&1
echo "$T done $(date +%T) complaints $(( $(complaints) - c0 ))" >> $O/summary.txt
echo METIS_AB_DONE >> $O/summary.txt
