#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# pipe_ab.sh TAG: why delegation loses on the pipe mutex (api_stress pipe:
# kd on 0.74-0.78 of kd off at 8-64 workers, sessions of 1.8 sections,
# half the waiters queued plainly; micro-select-20261201-64cpu README
# section 10). kdall44, fresh boot, 16/32/64 workers, 6 s, two rounds per
# step, every kd counter per run:
#   off       no daemon
#   on        the seeded daemon state, allow lists of the curves, two 10 s
#             learning runs at 64 first
#   adapt0    on, kd_adapt 0 (always delegation mode)
#   sticky0   on, kd_deleg_sticky 0
# Output /root/pipe/TAG (summary.txt, kdd.log).
T=${1:?tag}
B=/root/host_fs/kdlock/bench; J=/root/host_fs/kdlock/jit
O=/root/pipe/$T; mkdir -p $O
P=/sys/module/kernel/parameters
AL="api torture mm lkp paper grid net fs ctr"
for a in $AL; do cat $B/allow/$a.txt; done > $O/union.allow
[ -x /root/api_stress ] || gcc -O2 -pthread -o /root/api_stress $B/api_stress.c || exit 1
A0=$(cat $P/kd_adapt) S0=$(cat $P/kd_deleg_sticky)
stats() { grep -v "^#" /sys/kernel/debug/kdlock_stats; }
point() {	# point STEP N SECONDS
	local v
	stats > $O/s0
	v=$(timeout 60 /root/api_stress pipe $2 $3 | awk '/^mode/ {for (i = 1; i < NF; i++) if ($i == "rate") print $(i + 1)}')
	stats > $O/s1
	echo "$T $1 $2 ${v:-0} | $(paste $O/s0 $O/s1 | awk '{d=$4-$2; if (d) printf "%s %d ", $1, d}')" >> $O/summary.txt
}
echo "$T start $(uname -r) $(date +%T)" >> $O/summary.txt
for r in 1 2; do for n in 16 32 64; do point off $n 6; done; done
cp /root/kds_seed.json /root/kds_pipe.json
(cd $J || exit 1; setsid nohup /root/kdvenv/bin/python -u kd_daemon.py --state /root/kds_pipe.json \
	--allow $O/union.allow -v > $O/kdd.log 2>&1 < /dev/null & echo $! > $O/kdd.pid)
sleep 8
point learn 64 10; point learn 64 10
for r in 1 2; do
	echo $A0 > $P/kd_adapt; echo $S0 > $P/kd_deleg_sticky
	for n in 16 32 64; do point on $n 6; done
	echo 0 > $P/kd_adapt
	for n in 16 32 64; do point adapt0 $n 6; done
	echo $A0 > $P/kd_adapt; echo 0 > $P/kd_deleg_sticky
	for n in 16 32 64; do point sticky0 $n 6; done
	echo $S0 > $P/kd_deleg_sticky
done
kill -INT $(cat $O/kdd.pid); sleep 10
echo "$T pcpu $(python3 $B/vm/pcpu.py obj_stock memcg_stock 2>&1 | tr '\n' ' ')" >> $O/summary.txt
echo "$T done $(date +%T) complaints $(dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall')" >> $O/summary.txt
echo PIPE_AB_DONE >> $O/summary.txt
