#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# final_curves.sh native|kd: the reduced set of README section 10 (nine
# cases by the rule, plus lock1 and mmap1) on the final kernel and lists:
# kdall45 (user copies in sleepable sections, ABI 9; the per-CPU region
# policy of b624c2bd) with fdget_pos and shmem_file_write_iter out of the
# allow lists. 1, 8, 16, 32 and 64 workers, 6 s, three runs per point, no
# profile, will-it-scale without address-space randomisation. Tag f1.
#   native  kdnat26 (the native lock code has not changed), fresh boot
#   kd      kdall45, fresh boot: kd off; a new daemon state and three
#           learning passes of 30 s per case at 64 workers; kd on (allow
#           lists api torture mm lkp paper grid net fs ctr)
S=$(cd "$(dirname "$0")" && pwd)/screen.sh
O=/root/lkpres
G="api wis wisp vms vms2 perfb wis2 wisp2"
export ONLY="$(cat $(dirname "$S")/final-only.txt)"
export ALLOW="api torture mm lkp paper grid net fs ctr"
export NS="1 8 16 32 64" PN=999 DUR=6 NORAND=1 REPS=3
if [ "$1" = native ]; then
	bash $S native f1 $G > $O/f1-native.out 2>&1
	echo "F1_NATIVE_DONE $(date +%T)" >> $O/progress.txt
	exit
fi
bash $S off f1 $G > $O/f1-off.out 2>&1
rm -f /root/kds_lkp.json
for p in 1 2 3; do NS=64 DUR=30 REPS=1 bash $S on learn-f1-$p $G > $O/f1-learn$p.out 2>&1; done
bash $S on f1 $G > $O/f1-on.out 2>&1
cat /sys/kernel/debug/kdlock_stats > $O/f1-on-stats.txt
python3 /root/host_fs/kdlock/bench/vm/pcpu.py obj_stock memcg_stock > $O/f1-pcpu.txt
echo "F1_KD_DONE $(date +%T)" >> $O/progress.txt
