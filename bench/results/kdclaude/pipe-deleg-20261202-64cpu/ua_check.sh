#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# ua_check.sh TAG: user copies in sleepable sections (kdall45, fresh boot).
#   1. the standard kernel check (kdall_check.sh, ERA=0): locktorture,
#      run_corr plain and delegated, test-ww_mutex, mm_stress
#   2. api_stress pipe and seek at 4, 16 and 64 threads, 5 s, with the user
#      buffers on the stack and with pages dropped every 4 and every 16
#      operations (KD_UFAULT): kd off, then one daemon (allow lists of the
#      curves, new state): a learning round, then two measured rounds.
#      Every run must end "ok"; counters per run.
#   3. the same daemon: the other api_stress modes (setfd ofd xattr), the
#      futex mutex in threads (futex_shared, spin-class user accesses) and
#      will-it-scale pwrite3 in threads and processes, 64 workers
#   4. rates: pipe and seek at 16, 32, 64 threads, 6 s, three rounds, kd
#      off (before the daemon) and kd on
# Output /root/pipe/TAG.
T=${1:?tag}
B=/root/host_fs/kdlock/bench; J=/root/host_fs/kdlock/jit
O=/root/pipe/$T; mkdir -p $O
W=/root/lkpbench/wis-upstream
AL="api torture mm lkp paper grid net fs ctr"
for a in $AL; do cat $B/allow/$a.txt; done > $O/union.allow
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
c0=$(complaints)
echo "$T start $(uname -r) $(date +%T)" >> $O/summary.txt

# 1. the standard check
rm -rf /root/kdb && mkdir /root/kdb
rsync -a --exclude="*.o" --exclude=".*" $B /root/host_fs/kdlock/include /root/kdb/
make -C /lib/modules/$(uname -r)/build M=/root/kdb/bench modules > /root/kdb/make.log 2>&1 || echo "$T bench build failed" >> $O/summary.txt
sync; insmod /root/kdb/bench/kd_bench.ko
ERA=0 bash $B/results/kdclaude/kdall-native-20261117-64cpu/kdall_check.sh $T
rmmod kd_bench
cp /root/kdc6/$T.out $O/kdall_check.out
echo "$T check1 done $(date +%T) complaints $(( $(complaints) - c0 ))" >> $O/summary.txt

# 2-4. kd off
for m in pipe seek; do for n in 4 16 64; do for u in 0 4 16; do api off $m $n 5 $u; done; done; done
for r in 1 2 3; do for m in pipe seek; do for n in 16 32 64; do api rate-off $m $n 6 0; done; done; done
run off "pwrite3-threads n64" sh -c "cd /tmp && timeout 60 $W/pwrite3_threads -t 64 -s 6 | grep ^average"
echo "$T off done $(date +%T) complaints $(( $(complaints) - c0 ))" >> $O/summary.txt

# the daemon
rm -f /root/kds_ua.json
(cd $J || exit 1; setsid nohup /root/kdvenv/bin/python -u kd_daemon.py --state /root/kds_ua.json \
	--allow $O/union.allow -v > $O/kdd.log 2>&1 < /dev/null & echo $! > $O/kdd.pid)
sleep 8
for m in pipe seek; do for u in 0 4; do api learn $m 64 10 $u; done; done
for r in 1 2; do for m in pipe seek; do for n in 4 16 64; do for u in 0 4 16; do api on$r $m $n 5 $u; done; done; done; done
for m in setfd ofd xattr; do api on $m 64 5 0; done
run on "futex-mutex n64" sh -c "timeout 120 /root/futex_shared -t 64 -s 5 -m mutex | tr '\n' ' '"
run on "pwrite3-threads learn" sh -c "cd /tmp && timeout 60 $W/pwrite3_threads -t 64 -s 10 | grep ^average"
run on "pwrite3-threads n64" sh -c "cd /tmp && timeout 60 $W/pwrite3_threads -t 64 -s 6 | grep ^average"
run on "pwrite3-processes n64" sh -c "cd /tmp && timeout 60 $W/pwrite3_processes -t 64 -s 6 | grep ^average"
for r in 1 2 3; do for m in pipe seek; do for n in 16 32 64; do api rate-on $m $n 6 0; done; done; done
kill -INT $(cat $O/kdd.pid)
for i in $(seq 120); do pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null || break; sleep 1; done
echo "$T pcpu $(python3 $B/vm/pcpu.py obj_stock memcg_stock 2>&1 | tr '\n' ' ')" >> $O/summary.txt
echo "$T totals $(grep -E '^(delegated|handback|hb_user|user_restart|img_fixup|hb_region|done_in_region) ' /sys/kernel/debug/kdlock_stats | tr '\n' ' ')" >> $O/summary.txt
echo "$T done $(date +%T) complaints $(( $(complaints) - c0 )) not-ok $(grep -cE 'FAILED|MISMATCH' $O/summary.txt)" >> $O/summary.txt
echo UA_CHECK_DONE >> $O/summary.txt
