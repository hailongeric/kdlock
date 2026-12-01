#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# mm_contrast_native.sh TAG: will-it-scale mmap1 (64 threads, 6 s) and
# Metis wrmem (64 workers) on the native twin (kdnat26): each once without
# tracing (rate, page faults from /proc/vmstat) and once under contrast.bt.
# Output /root/metis/TAG.
T=${1:?tag}
S=$(cd "$(dirname "$0")" && pwd)
O=/root/metis/$T; mkdir -p $O
M=/root/appbench/ivm/metis W=/root/lkpbench/wis-upstream
pgf() { awk '$1 == "pgfault" {print $2}' /proc/vmstat; }
mmap1() { cd /tmp && timeout 60 $W/mmap1_threads -t 64 -s 6 2>&1 | grep "^average:" | cut -d: -f2; cd /; }
metis() { local t0 t1; cd $M; t0=$(date +%s.%N); timeout 600 taskset -c 0-63 ./obj/app/wrmem -p 64 > $O/out-metis.txt 2>&1
	t1=$(date +%s.%N); cd /; awk -v a=$t0 -v b=$t1 'BEGIN {printf "%.3f s\n", b - a}'; }
plain() {	# plain NAME: one run, its rate and page faults
	local f0=$(pgf) v; v=$($1); echo "$T native $1 $v pgfault $(( $(pgf) - f0 ))" >> $O/summary.txt
}
traced() {	# traced NAME: one run under contrast.bt
	local p i v
	bpftrace $S/contrast.bt > $O/contrast-$1.txt 2>&1 &
	p=$!
	for i in $(seq 120); do grep -qE "^Attach|ERROR" $O/contrast-$1.txt && break; sleep 0.5; done
	v=$($1); kill -INT $p; wait $p
	echo "$T native traced $1 $v" >> $O/summary.txt
}
echo "$T start $(uname -r) $(date +%T)" >> $O/summary.txt
grep -E " (__vma_start_exclude_readers|handle_mm_fault|lock_mm_and_find_vma|commit_merge|schedule)$" /proc/kallsyms > $O/syms.txt
plain mmap1; plain metis
traced mmap1; traced metis
echo MMC_NATIVE_DONE >> $O/summary.txt
