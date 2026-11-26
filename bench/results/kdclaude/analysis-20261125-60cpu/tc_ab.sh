#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# tc_ab.sh TAG: on kdtc1 (native locks; files_struct.file_lock and
# file_lock_context.flc_lock switchable, CONFIG_KDLOCK_API), in one boot,
# Native / kd / the original TCLock on those two lock objects, alternating
# at every point: will-it-scale lock1, lock2, dup1, open1, open2 (threads of
# one process: the shared file table's file_lock; lock2 also one file's
# flc_lock) and SQLite readers (the database file's flc_lock). Each
# benchmark process takes its backend when its objects are created
# (kd_api / kd_api_tc at fork and at the file's first lock). kd: one
# daemon (allow lists api grid), two learning passes. 10 s per point.
T=${1:?tag}
S=/root/host_fs/kdlock; A=/root/appbench; O=/root/tcab; mkdir -p $O
P=/sys/module/kernel/parameters; ST=/sys/kernel/debug/kdlock_stats; TM=/root/tctmp
X=$S/bench/results/kdclaude/analysis-20261125-60cpu
snap() { grep -v "^#" $ST > $1; }
diffst() { paste $1 $2 | awk '{d=$4-$2; if (d) printf "%s %d ", $1, d}'; }
cx() { dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU|Out of memory|stack-protector|general protection'; }
ulimit -n 65536; ulimit -c 0
echo "$T start $(uname -r) $(date +%T) complaints $(cx)" >> $O/$T.txt
# TCLock spin module (unchanged tclock_backend, NUMA order) and the glue
if ! grep -q "TCLock spinlock registered" <(dmesg); then
	bash $S/bench/vm/tcbuild.sh /mnt/kdlock-builds/kda/outtc > $O/$T-tcbuild.txt 2>&1 || { echo "tcbuild failed" >> $O/$T.txt; exit 1; }
	rm -rf /root/tcglue; cp -r $S/bench/tcglue /root/tcglue
	make -C /mnt/kdlock-builds/kda/outtc M=/root/tcglue KBUILD_EXTRA_SYMBOLS=/root/tc/spin/Module.symvers modules > $O/$T-glue.txt 2>&1 || { echo "glue build failed" >> $O/$T.txt; exit 1; }
	sync
	insmod /root/tc/spin/tclock_backend_km.ko || { echo "insmod tclock failed" >> $O/$T.txt; exit 1; }
	insmod /root/tcglue/kd_tc_glue.ko || { echo "insmod glue failed" >> $O/$T.txt; exit 1; }
fi
dmesg | grep -q "TCLock spinlock registered" || { echo "TCLock not registered" >> $O/$T.txt; exit 1; }
eval "$(sed -n '/^sq_prep() {/,/^}/p; /^sq_run() {/,/^}/p' $X/rehot_ab.sh)"
mkdir -p $TM; mountpoint -q $TM || mount -t tmpfs -o size=2G tmpfs $TM
mountpoint -q /tmp || mount -t tmpfs -o size=8G tmpfs /tmp
backend() {	# native | kd | tclock: for the objects created from now on
	case $1 in
	native) echo 0 > $P/kd_api; echo 0 > $P/kd_api_tc;;
	kd) echo 1 > $P/kd_api; echo 0 > $P/kd_api_tc;;
	tclock) echo 0 > $P/kd_api; echo 1 > $P/kd_api_tc;;
	esac
}
run1() {	# CASE N SECONDS -> rate
	case $1 in
	sqlite) sq_prep; sq_run $2 $3;;
	# The benchmark process starts with a file table for 320 descriptors
	# (descriptor 300 open in the shell that forks it), for every backend:
	# its threads never grow the table under contention (see tc_ok).
	*) (exec 300< /dev/null; cd $A/tclocks/will-it-scale && timeout 120 setarch linux64 -R ./build/${1}_threads -t $2 -s $3 -n 32 2>&1 | grep "^average:" | cut -d: -f2);;
	esac
}
CASES=${TC_CASES:-"lock1 lock2 dup1 open1 open2 sqlite"}
# TCLock cannot run a section that sleeps: alloc_fd() grows the file table
# inside the file_lock section (expand_files() drops the lock, allocates,
# takes it again), which under TCLock panicked the guest (stack-protector
# in expand_files, dup1 at 32 threads, run t1). The table grows past 64
# descriptors (lock1 at 48 threads panicked the same way in run t2). Since
# run t3 every will-it-scale process starts with a table that is large
# enough (run1), so TCLock runs at every point; TC_LIMIT=1 restores the
# limit of 16 threads for dup1, open1 and open2.
# A TCLock waiter whose CPU has another task to run calls schedule() from
# its wait loop, on TCLock's per-CPU shadow stack; with 60 threads that
# panicked the guest (stack-protector in __schedule, open2 at 60 threads,
# run t3). TC_MAX_N (default 32, the largest count every case has run at)
# bounds TCLock's points.
tc_ok() {
	[ $2 -le ${TC_MAX_N:-32} ] || return 1
	[ "${TC_LIMIT:-0}" = 1 ] || return 0
	case $1 in dup1|open1|open2) [ $2 -le 16 ];; *) true;; esac
}
point() {	# LABEL BACKEND CASE N SECONDS
	backend $2
	snap $O/s0; local c0=$(cx)
	local r=$(run1 $3 $4 $5)
	snap $O/s1
	backend native
	echo "$T $1 $2 $3 $4 ${r:-0} complaints $(( $(cx) - c0 )) | $(diffst $O/s0 $O/s1)" >> $O/$T.txt
}
# smoke test of TCLock on each case first (8 workers, 3 s)
[ "${TC_SMOKE:-1}" = 1 ] && for c in $CASES; do point smoke tclock $c ${TC_SMOKE_N:-8} 3; done
for a in api grid; do cat $S/bench/allow/$a.txt; done > /root/allow_tc.txt
rm -f /root/kds_tc.json
(cd $S/jit || exit 1; setsid nohup /root/kdvenv/bin/python -u kd_daemon.py --state /root/kds_tc.json \
	--allow /root/allow_tc.txt -v > $O/$T-kdd.log 2>&1 < /dev/null & echo $! > $O/kdd.pid)
sleep 5
for i in 1 2; do for c in $CASES; do for n in 32 60; do point learn$i kd $c $n 6; done; done; done
k=0
for n in ${TC_WORKERS:-8 16 32 48 60}; do
	for c in $CASES; do
		case $((k % 3)) in 0) o="native kd tclock";; 1) o="kd tclock native";; 2) o="tclock native kd";; esac
		k=$((k + 1))
		for b in $o; do
			[ $b = tclock ] && ! tc_ok $c $n && continue
			point run $b $c $n 10
		done
	done
done
backend native
kill -INT $(cat $O/kdd.pid)
for i in $(seq 90); do pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null || break; sleep 1; done
echo "TCAB_DONE $T $(date +%T) complaints $(cx) daemon left $(pgrep -fc '^/root/kdvenv/bin/python -u kd_daemon.py')" >> $O/$T.txt
