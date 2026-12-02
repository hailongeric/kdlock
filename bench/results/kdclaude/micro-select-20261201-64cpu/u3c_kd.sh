#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# u3c_kd.sh: the kd-on half of the curves again after the hang of README
# section 5, with the translator that makes every per-CPU region exit a
# frontier (b624c2bd). kd off is u3b_kd.sh's pass of 14:46-17:00 (the same
# kernel; kd off does not use the translator). On kdall44, fresh boot: the
# seeded daemon state, two learning passes of 30 s per case at 64 workers,
# kd on at 1, 8, 16, 32 and 64 workers, 6 s per point, tag u3c (learning
# tags learn-u3c-*).
S=$(cd "$(dirname "$0")" && pwd)/screen.sh
O=/root/lkpres
G="api wis wisp sng vms hackbench futex ebizzy tlbflush unixbench wis2 wisp2 sng2 vms2 perfb"
export ONLY="$(cat $(dirname "$S")/u3-only.txt)"
export ALLOW="api torture mm lkp paper grid net fs ctr"
export NS="1 8 16 32 64" PN=999 DUR=6
cp /root/kds_seed.json /root/kds_lkp.json
for p in 1 2; do NS=64 DUR=30 bash $S on learn-u3c-$p $G > $O/u3c-learn$p.out 2>&1; done
echo "U3C_LEARN_DONE $(date +%T)" >> $O/progress.txt
bash $S on u3c $G > $O/u3c-on.out 2>&1
cat /sys/kernel/debug/kdlock_stats > $O/u3c-on-stats.txt
python3 /root/host_fs/kdlock/bench/vm/pcpu.py obj_stock memcg_stock > $O/u3c-pcpu.txt
echo "U3C_KD_DONE $(date +%T)" >> $O/progress.txt
