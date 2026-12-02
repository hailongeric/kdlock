#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# ua_check2.sh TAG: ua_check.sh's user-copy steps again after two faults of
# the test itself in ua1 (the seek buffer of KD_UFAULT did not cross its
# page boundary and the drop hit memory past the mapping; setfd at 64
# threads ran out of file descriptors at the default limit), plus a restart
# stress and the rates with the two losing sites denied. kdall45, fresh
# boot. ua1's standard check (kdall_check.sh) is not repeated: same kernel.
#   off     pipe and seek at 4, 16, 64 threads, 5 s, KD_UFAULT 0, 4, 16;
#           setfd; rates (16, 32, 64, 6 s, three rounds) of pipe, seek and
#           will-it-scale pwrite3 in threads
#   on      one daemon (allow lists of the curves, new state): learning,
#           then the same runs twice; setfd, ofd, xattr; the futex mutex;
#           pwrite3 in threads and processes; the rates
#   stress  kd_site_bad_pct 100 (no site is switched off, so every faulting
#           copy of a delegated section restarts): pipe and seek at 16 and
#           64 threads, 10 s, KD_UFAULT 4 and 3
#   deny    a second daemon with fdget_pos and shmem_file_write_iter denied:
#           the rates
# Output /root/pipe/TAG.
T=${1:?tag}
B=/root/host_fs/kdlock/bench; J=/root/host_fs/kdlock/jit
O=/root/pipe/$T; mkdir -p $O
W=/root/lkpbench/wis-upstream
P=/sys/module/kernel/parameters
ulimit -n 65536
AL="api torture mm lkp paper grid net fs ctr"
for a in $AL; do cat $B/allow/$a.txt; done > $O/union.allow
printf 'fdget_pos\nshmem_file_write_iter\n' > $O/two.deny
stats() { grep -v "^#" /sys/kernel/debug/kdlock_stats; }
complaints() { dmesg | grep -ciE "BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU"; }
gcc -O2 -Wall -pthread -o /root/api_stress_uf $B/api_stress.c || exit 1
gcc -O2 -Wall -pthread -o /root/futex_shared $B/futex_shared.c || exit 1
run() {	# run STEP LABEL CMD...: one run, its last line and the counters
	local step=$1 label=$2 v; shift 2
	stats > $O/s0
	v=$("$@" 2>&1 | tail -1)
	stats > $O/s1
	echo "$T $step $label | $v | $(paste $O/s0 $O/s1 | awk '{d=$4-$2; if (d) printf "%s %d ", $1, d}')" >> $O/summary.txt
}
api() {	# api STEP MODE N SECONDS UFAULT
	if [ $5 = 0 ]; then run $1 "$2 n$3 uf0" timeout 120 /root/api_stress_uf $2 $3 $4
	else run $1 "$2 n$3 uf$5" env KD_UFAULT=$5 timeout 120 /root/api_stress_uf $2 $3 $4; fi
}
pw() { run $1 "pwrite3-$2 n$3" sh -c "cd /tmp && timeout 60 setarch x86_64 -R $W/pwrite3_$2 -t $3 -s ${4:-6} | grep ^average"; }
rates() {	# rates STEP
	local r m n
	for r in 1 2 3; do
		for m in pipe seek; do for n in 16 32 64; do api $1 $m $n 6 0; done; done
		for n in 16 32 64; do pw $1 threads $n; done
	done
}
daemon() {	# daemon LOG [DENYFILE]
	rm -f /root/kds_ua.json
	(cd $J || exit 1; setsid nohup /root/kdvenv/bin/python -u kd_daemon.py --state /root/kds_ua.json \
		--allow $O/union.allow ${2:+--deny $2} -v > $1 2>&1 < /dev/null & echo $! > $O/kdd.pid)
	sleep 8
}
stop() {	# stop LOG: stop the daemon and drop its images
	kill -INT $(cat $O/kdd.pid)
	for i in $(seq 120); do pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null || break; sleep 1; done
	/root/kdvenv/bin/python $B/vm/kd_drop_sites.py $1 >> $O/drops.txt 2>&1
}
learn() {
	local m u
	for m in pipe seek; do for u in 0 4; do api learn $m 64 10 $u; done; done
	pw learn threads 64 10
}
c0=$(complaints)
echo "$T start $(uname -r) $(date +%T) nofile $(ulimit -n)" >> $O/summary.txt

for m in pipe seek; do for n in 4 16 64; do for u in 0 4 16; do api off $m $n 5 $u; done; done; done
api off setfd 64 5 0
rates rate-off
echo "$T off done $(date +%T) complaints $(( $(complaints) - c0 ))" >> $O/summary.txt

daemon $O/kdd.log
learn
for r in 1 2; do for m in pipe seek; do for n in 4 16 64; do for u in 0 4 16; do api on$r $m $n 5 $u; done; done; done; done
for m in setfd ofd xattr; do api on $m 64 5 0; done
run on "futex-mutex n64" sh -c "timeout 120 /root/futex_shared -t 64 -s 5 -m mutex | tr '\n' ' '"
pw on processes 64
sleep 125	# the denials of the forced-fault runs run out (60 s, 120 s)
rates rate-on
echo "$T on done $(date +%T) complaints $(( $(complaints) - c0 ))" >> $O/summary.txt

B0=$(cat $P/kd_site_bad_pct); echo 100 > $P/kd_site_bad_pct
for m in pipe seek; do for n in 16 64; do for u in 4 3; do api stress $m $n 10 $u; done; done; done
echo $B0 > $P/kd_site_bad_pct
echo "$T stress done $(date +%T) complaints $(( $(complaints) - c0 ))" >> $O/summary.txt
stop $O/kdd.log

daemon $O/kdd-deny.log $O/two.deny
learn
rates rate-deny
stop $O/kdd-deny.log
echo "$T pcpu $(python3 $B/vm/pcpu.py obj_stock memcg_stock 2>&1 | tr '\n' ' ')" >> $O/summary.txt
echo "$T totals $(grep -E '^(delegated|handback|hb_user|user_restart|img_fixup|hb_region|done_in_region) ' /sys/kernel/debug/kdlock_stats | tr '\n' ' ')" >> $O/summary.txt
echo "$T done $(date +%T) complaints $(( $(complaints) - c0 )) not-ok $(grep -cE 'FAILED|MISMATCH|Inconsist' $O/summary.txt) lines $(grep -c ' | ' $O/summary.txt) ok-lines $(grep -cE ' ok( |$)' $O/summary.txt)" >> $O/summary.txt
echo UA_CHECK2_DONE >> $O/summary.txt
