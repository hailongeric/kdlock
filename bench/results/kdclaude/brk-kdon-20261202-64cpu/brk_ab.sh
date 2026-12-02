#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# brk_ab.sh TAG: will-it-scale brk1 with kd on ran at about half of kd off
# with nothing delegated (micro-select-20261201-64cpu README section 8).
# kdall44, fresh boot, brk1 at 32 and 64 threads (6 s), three rounds per
# step, every kdlock_stats counter per run:
#   off     no daemon
#   on      daemon: the seeded state (/root/kds_seed.json copied), allow
#           lists api torture mm lkp paper grid net fs ctr, two 10 s
#           learning runs at 64 first
#   empty   daemon with an empty allow list (delegation enabled, its
#           start drops the images of the sites it does not allow)
#   nobrk   daemon as "on" with __do_sys_brk denied (--deny)
# Output /root/brk/TAG.
T=${1:?tag}
B=/root/host_fs/kdlock/bench; J=/root/host_fs/kdlock/jit
O=/root/brk/$T; mkdir -p $O
W=/root/lkpbench/wis-upstream
AL="api torture mm lkp paper grid net fs ctr"
for a in $AL; do cat $B/allow/$a.txt; done > $O/union.allow
echo "# empty: refuse every site" > $O/empty.allow
echo "__do_sys_brk" > $O/brk.deny
stats() { grep -v "^#" /sys/kernel/debug/kdlock_stats; }
complaints() { dmesg | grep -ciE "BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU"; }
point() {	# point STEP N SECONDS
	local v
	stats > $O/s0
	v=$(cd /tmp && timeout 90 $W/brk1_threads -t $2 -s $3 2>&1 | grep "^average:" | cut -d: -f2)
	stats > $O/s1
	echo "$T $1 $2 ${v:-0} | $(paste $O/s0 $O/s1 | awk '{d=$4-$2; if (d) printf "%s %d ", $1, d}')" >> $O/summary.txt
}
daemon() {	# daemon STEP ALLOWFILE [DENYFILE]
	cp /root/kds_seed.json /root/kds_brk.json
	(cd $J || exit 1; setsid nohup /root/kdvenv/bin/python -u kd_daemon.py --state /root/kds_brk.json \
		--allow $2 ${3:+--deny $3} -v > $O/kdd-$1.log 2>&1 < /dev/null & echo $! > $O/kdd.pid)
	sleep 8
	for i in $(seq 60); do [ "$(grep -c 'instructions,' $O/kdd-$1.log)" -ge 5 ] && break; sleep 1; done
	echo "$T $1 daemon up, $(grep -c 'instructions,' $O/kdd-$1.log) images after $i s" >> $O/summary.txt
}
stop() {	# stop STEP: stop the daemon and drop its images (a daemon leaves them loaded)
	kill -INT $(cat $O/kdd.pid)
	for i in $(seq 120); do pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null || break; sleep 1; done
	/root/kdvenv/bin/python $B/vm/kd_drop_sites.py $O/kdd-$1.log >> $O/drops.txt 2>&1
}
c0=$(complaints)
echo "$T start $(uname -r) $(date +%T)" >> $O/summary.txt
for r in 1 2 3; do point off 32 6; point off 64 6; done
daemon on $O/union.allow
point learn 64 10; point learn 64 10
for r in 1 2 3; do point on 32 6; point on 64 6; done
stop on
daemon empty $O/empty.allow
for r in 1 2 3; do point empty 32 6; point empty 64 6; done
stop empty
daemon nobrk $O/union.allow $O/brk.deny
point learn-nobrk 64 10
for r in 1 2 3; do point nobrk 32 6; point nobrk 64 6; done
stop nobrk
for r in 1 2; do point off2 32 6; point off2 64 6; done
echo "$T pcpu $(python3 $B/vm/pcpu.py obj_stock memcg_stock 2>&1 | tr '\n' ' ')" >> $O/summary.txt
echo "$T done $(date +%T) complaints $(( $(complaints) - c0 ))" >> $O/summary.txt
echo BRK_AB_DONE >> $O/summary.txt
