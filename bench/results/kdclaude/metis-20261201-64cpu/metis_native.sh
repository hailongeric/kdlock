#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# metis_native.sh TAG: Metis wrmem (IntervalVM's copy, default input, as
# TCLock's vbench) on the native twin (kdnat26, fresh boot). Wall time at 1
# (once), 8, 16, 32, 48 and 64 workers (wrmem -p N under taskset 0..N-1),
# two rounds; then at 64 workers, one run each: a profile with call chains
# (perf record -a -g, whole run), the lock time (lockwait.bt of
# ../micro-select-20261201-64cpu), the lock waits by caller and lock
# (lockcallers.bt), the mmap lock's takers and the system calls
# (mmapcallers.bt). Output /root/metis/TAG.
T=${1:?tag}
S=$(cd "$(dirname "$0")" && pwd); LW=$S/../micro-select-20261201-64cpu/lockwait.bt
O=/root/metis/$T; mkdir -p $O
M=/root/appbench/ivm/metis
complaints() { dmesg | grep -ciE "BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU"; }
run() {	# run N: wall seconds and exit status of one wrmem run
	local t0 t1 ok
	cd $M; t0=$(date +%s.%N)
	timeout 1200 taskset -c 0-$(($1 - 1)) ./obj/app/wrmem -p $1 > $O/out-$1.txt 2>&1; ok=$?
	t1=$(date +%s.%N); cd /
	echo "$(awk -v a=$t0 -v b=$t1 'BEGIN {printf "%.3f", b - a}') exit=$ok"
}
bt() {	# bt SCRIPT NAME: one run at 64 workers under bpftrace
	local p i r
	bpftrace $1 > $O/$2.txt 2>&1 &
	p=$!
	for i in $(seq 120); do grep -qE "^Attach" $O/$2.txt && break; sleep 0.5; done
	r=$(run 64)
	kill -INT $p; wait $p
	echo "elapsed ${r%% *} workers 64" >> $O/$2.txt
	echo "$T native $2 64 $r" >> $O/summary.txt
}
c0=$(complaints)
echo "$T native start $(uname -r) $(date +%T)" >> $O/summary.txt
echo "$T native time 1 $(run 1)" >> $O/summary.txt
for r in 1 2; do for n in 8 16 32 48 64; do echo "$T native time $n $(run $n)" >> $O/summary.txt; done; done
cd $M
perf record -a -g -F 499 -o $O/perf.data -- taskset -c 0-63 ./obj/app/wrmem -p 64 > $O/out-perf.txt 2>&1
cd /
perf report -i $O/perf.data --no-children --sort sym --stdio --percent-limit 0.5 -g none 2>/dev/null | grep -v "^$" | head -80 > $O/prof-flat.txt
perf report -i $O/perf.data --no-children --sort sym --stdio --percent-limit 2 -g caller,0.5,callee,function,percent 2>/dev/null | grep -v "^$" | head -700 > $O/prof-callers.txt
rm -f $O/perf.data
bt $LW lockwait
bt $S/lockcallers.bt lockcallers
bt $S/mmapcallers.bt mmapcallers
echo "$T native done $(date +%T) complaints $(( $(complaints) - c0 ))" >> $O/summary.txt
echo METIS_NATIVE_DONE >> $O/summary.txt
