#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# fb_check.sh TAG [CONFIG]: filebench varmail at 60 threads with delegation
# (state and allow list of macro.sh), RUNS times, full output kept. A run
# that has not finished after 60 s gets the kernel stacks of all its
# threads recorded before it is killed. CONFIG: a translator config JSON
# for the daemon (e.g. {"user_access": false}).
T=${1:?tag}; C=$2
B=/root/lkpbench; F=$B/filebench/inst; O=/root/fbc/$T; rm -rf $O; mkdir -p $O
d=/root/lkpfs
(cd /root/host_fs/kdlock/jit || exit 1; setsid nohup /root/kdvenv/bin/python -u kd_daemon.py --state /root/kds_macro.json \
	--allow /root/allow_macro.txt -v ${C:+--config $C} > $O/kdd.log 2>&1 < /dev/null & echo $! > $O/kdd.pid)
sleep 30
for r in $(seq ${RUNS:-5}); do
	mkdir -p $d; mountpoint -q $d && umount $d; mount -t tmpfs -o size=8G tmpfs $d
	sed -e "s#^set \$dir=.*#set \$dir=$d#" -e "s#^set \$nthreads=.*#set \$nthreads=60#" \
	    -e "s#^run .*#run 10#" $F/share/filebench/workloads/varmail.f > $O/fb.f
	echo 0 > /proc/sys/kernel/randomize_va_space
	s0=$(awk '$1~/^(delegated|handback|hb_user|hb_frontier|hb_miss)$/{printf "%s %s ", $1, $2}' /sys/kernel/debug/kdlock_stats)
	t0=$(date +%s)
	$F/bin/filebench -f $O/fb.f > $O/run$r.out 2>&1 &
	p=$!
	for i in $(seq 60); do kill -0 $p 2>/dev/null || break; sleep 1; done
	if kill -0 $p 2>/dev/null; then
		echo "run $r: still running after 60 s" >> $O/summary.txt
		for t in /proc/[0-9]*; do
			c=$(cat $t/comm 2>/dev/null); [ "$c" = filebench ] || [ "$c" = go_filebench ] || continue
			for th in $t/task/*; do echo "== $th $(cat $th/comm) $(cat $th/wchan 2>/dev/null)"; cat $th/stack 2>/dev/null; done
		done > $O/run$r.stacks 2>&1
		pkill -9 -f "$F/bin/filebench"
	fi
	wait $p 2>/dev/null
	echo 2 > /proc/sys/kernel/randomize_va_space
	cd /; umount $d 2>/dev/null
	echo "run $r: $(( $(date +%s) - t0 )) s, $(grep -o 'IO Summary.*' $O/run$r.out | head -1) | $s0| $(awk '$1~/^(delegated|handback|hb_user|hb_frontier|hb_miss)$/{printf "%s %s ", $1, $2}' /sys/kernel/debug/kdlock_stats)" >> $O/summary.txt
done
kill -INT $(cat $O/kdd.pid)
for i in $(seq 90); do pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null || break; sleep 1; done
echo "FBC_DONE complaints $(dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU')" >> $O/summary.txt
