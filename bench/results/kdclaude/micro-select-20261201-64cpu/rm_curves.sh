#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# rm_curves.sh native|kd: the will-it-scale cases of the reduced set (README
# section 10: dup1, pthread_mutex4, fallocate2 and pwrite3 in processes,
# lock1, mmap1) and brk1, brk2 again without address-space randomisation
# (NORAND: setarch -R), three runs per point, 1, 8, 16, 32 and 64 workers,
# 6 s, no profile. Tag rm1.
#   native  kdnat26, fresh boot
#   kd      kdall44, fresh boot: kd off; the seeded daemon state, two
#           learning passes of 30 s at 64 workers; kd on (the allow lists
#           of the curves; translator b624c2bd, daemon ac959c33)
S=$(cd "$(dirname "$0")" && pwd)/screen.sh
O=/root/lkpres
G="wis wisp wis2 wisp2"
export ONLY="$(cat $(dirname "$S")/rm-only.txt)"
export ALLOW="api torture mm lkp paper grid net fs ctr"
export NS="1 8 16 32 64" PN=999 DUR=6 NORAND=1 REPS=3
if [ "$1" = native ]; then
	bash $S native rm1 $G > $O/rm1-native.out 2>&1
	echo "RM1_NATIVE_DONE $(date +%T)" >> $O/progress.txt
	exit
fi
bash $S off rm1 $G > $O/rm1-off.out 2>&1
cp /root/kds_seed.json /root/kds_lkp.json
for p in 1 2; do NS=64 DUR=30 REPS=1 bash $S on learn-rm1-$p $G > $O/rm1-learn$p.out 2>&1; done
bash $S on rm1 $G > $O/rm1-on.out 2>&1
python3 /root/host_fs/kdlock/bench/vm/pcpu.py obj_stock memcg_stock > $O/rm1-pcpu.txt
echo "RM1_KD_DONE $(date +%T)" >> $O/progress.txt
