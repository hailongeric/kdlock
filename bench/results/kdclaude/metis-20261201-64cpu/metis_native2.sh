#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# metis_native2.sh TAG: the bpftrace part of metis_native.sh again, with
# scripts that need no tracepoint arguments (the guest kernels have no BTF,
# and bpftrace 0.25 refused the first ones): lock time over the whole run
# (lockwait2.bt), the rwsem slow paths by semaphore and stack
# (rwsemwait.bt), the mmap lock's takers and the system calls
# (mmapcallers2.bt); one run at 64 workers each, plus one run without
# tracing. Native twin kdnat26. Output /root/metis/TAG.
T=${1:?tag}
S=$(cd "$(dirname "$0")" && pwd)
O=/root/metis/$T; mkdir -p $O
M=/root/appbench/ivm/metis
run() {
	local t0 t1 ok
	cd $M; t0=$(date +%s.%N)
	timeout 1200 taskset -c 0-$(($1 - 1)) ./obj/app/wrmem -p $1 > $O/out-$1.txt 2>&1; ok=$?
	t1=$(date +%s.%N); cd /
	echo "$(awk -v a=$t0 -v b=$t1 'BEGIN {printf "%.3f", b - a}') exit=$ok"
}
bt() {
	local p i r
	bpftrace $1 > $O/$2.txt 2>&1 &
	p=$!
	for i in $(seq 120); do grep -qE "^Attach|ERROR" $O/$2.txt && break; sleep 0.5; done
	r=$(run 64)
	kill -INT $p 2>/dev/null; wait $p
	echo "elapsed ${r%% *} workers 64" >> $O/$2.txt
	echo "$T native $2 64 $r" >> $O/summary.txt
}
echo "$T native start $(uname -r) $(date +%T)" >> $O/summary.txt
grep -E " (finish_task_switch[.a-z0-9]*|__mmap_lock_do_trace_start_locking|rwsem_down_(read|write)_slowpath|__x64_sys_(mmap|munmap|brk|madvise|mprotect|mremap))$" /proc/kallsyms > $O/syms.txt
echo "$T native time 64 $(run 64)" >> $O/summary.txt
bt $S/lockwait2.bt lockwait2
bt $S/rwsemwait.bt rwsemwait
bt $S/mmapcallers2.bt mmapcallers2
echo "$T native time 64 $(run 64)" >> $O/summary.txt
echo METIS_NATIVE2_DONE >> $O/summary.txt
