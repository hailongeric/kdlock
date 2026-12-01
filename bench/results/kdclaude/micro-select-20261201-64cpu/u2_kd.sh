#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# u2_kd.sh: kd on the candidates of the native screening u1 (u2-only.txt: an
# extended regex of their IDs), on kdall44 in a fresh boot, 64 workers, 6 s
# per point, no profile (PN unused: perf record makes mm sections hand back
# and slows mmap): kd off (plain paths), two learning passes (10 s, one
# daemon state), kd on (allow lists api torture mm lkp paper grid net fs
# ctr). A screening, one run per point. Output in /root/lkpres, tags u2 and
# learn-u2-*.
S=$(cd "$(dirname "$0")" && pwd)/screen.sh
O=/root/lkpres
G="api wis wisp sng vms hackbench futex ebizzy tlbflush unixbench wis2 wisp2 sng2 vms2 perfb"
export ONLY="$(cat $(dirname "$S")/u2-only.txt)"
export ALLOW="api torture mm lkp paper grid net fs ctr"
export NS=64 PN=999 DUR=6
bash $S off u2 $G > $O/u2-off.out 2>&1
echo "U2_OFF_DONE $(date +%T)" >> $O/progress.txt
rm -f /root/kds_lkp.json
for p in 1 2; do DUR=10 bash $S on learn-u2-$p $G > $O/u2-learn$p.out 2>&1; done
echo "U2_LEARN_DONE $(date +%T)" >> $O/progress.txt
bash $S on u2 $G > $O/u2-on.out 2>&1
cat /sys/kernel/debug/kdlock_stats > $O/u2-on-stats.txt
python3 /root/host_fs/kdlock/bench/vm/pcpu.py obj_stock memcg_stock > $O/u2-pcpu.txt
echo "U2_DONE $(date +%T)" >> $O/progress.txt
