#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# u4_lockwait.sh: the lock time of every micro-benchmark candidate on the
# native twin (kdnat26, fresh boot) at 64 workers, 6 s per point, measured
# over the whole run: spinning from a flat perf profile, sleeping from the
# lock contention tracepoints and the scheduler (lockwait.bt). First
# a check at 2 workers that the script attaches and reports. Output in
# /root/lkpres, tag u4 (lockwait/u4-native-ID.txt).
S=$(cd "$(dirname "$0")" && pwd)/screen.sh
O=/root/lkpres
export LOCKWAIT=1 DUR=6
NS=2 PN=2 ONLY='^api-setfd$' bash $S native u4check api > $O/u4-check.out 2>&1
f=$O/lockwait/u4check-native-api-setfd.txt
if ! grep -q "^perf # Samples" $f || ! grep -q "^elapsed" $f || grep -q "ERROR" $f; then
	echo "U4_FAILED check $(date +%T)" >> $O/progress.txt; exit 1
fi
export NS=64 PN=64
bash $S native u4 api wis wisp sng vms hackbench futex ebizzy tlbflush unixbench wis2 wisp2 sng2 vms2 perfb > $O/u4-native.out 2>&1
echo "U4_DONE $(date +%T)" >> $O/progress.txt
