#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# brk_layout.sh TAG: is brk1's regime set by the address-space layout? kd
# off, kdall44, the running boot, brk1 at 32 threads (6 s): eight runs as
# before (ASLR on) and eight under setarch -R (no randomisation), each with
# the maple tree operations counted (spanning.bt). Output /root/brk/TAG.
T=${1:?tag}
S=$(cd "$(dirname "$0")" && pwd)
O=/root/brk/$T; mkdir -p $O
W=/root/lkpbench/wis-upstream
run() {	# run LABEL R [setarch...]
	local l=$1 r=$2 p i v; shift 2
	bpftrace $S/spanning.bt > $O/sp-$l-$r.txt 2>&1 &
	p=$!
	for i in $(seq 60); do grep -qE "^Attach|ERROR" $O/sp-$l-$r.txt && break; sleep 0.5; done
	v=$(cd /tmp && timeout 90 "$@" $W/brk1_threads -t 32 -s 6 2>&1 | grep "^average:" | cut -d: -f2)
	kill -INT $p; wait $p
	echo "$T $l $r ${v:-0} $(grep -E '^@' $O/sp-$l-$r.txt | tr -d ':' | tr '\n' ' ')" >> $O/summary.txt
}
for r in 1 2 3 4 5 6 7 8; do run aslr $r env; run norand $r setarch x86_64 -R; done
echo BRK_LAYOUT_DONE >> $O/summary.txt
