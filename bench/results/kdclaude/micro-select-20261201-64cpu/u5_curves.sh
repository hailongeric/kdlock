#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# u5_curves.sh native|kd: the 36 cases that the lock time share of u4
# selects at 50% and the CPU lock share of u1 did not (u5-only.txt), as the
# others were measured: 1, 8, 16, 32 and 64 workers, 6 s per point, no
# profile (PN unused), one run per point, tag u5.
#   native  on the native twin (kdnat26), fresh boot
#   kd      on kdall44, fresh boot: kd off; the seeded daemon state and two
#           learning passes of 30 s per case at 64 workers; kd on (allow
#           lists api torture mm lkp paper grid net fs ctr); the translator
#           of b624c2bd and the daemon of ac959c33, as u3c_kd.sh
S=$(cd "$(dirname "$0")" && pwd)/screen.sh
O=/root/lkpres
G="api wis wisp sng vms hackbench futex ebizzy tlbflush unixbench wis2 wisp2 sng2 vms2 perfb"
export ONLY="$(cat $(dirname "$S")/u5-only.txt)"
export ALLOW="api torture mm lkp paper grid net fs ctr"
export NS="1 8 16 32 64" PN=999 DUR=6
if [ "$1" = native ]; then
	bash $S native u5 $G > $O/u5-native.out 2>&1
	echo "U5_NATIVE_DONE $(date +%T)" >> $O/progress.txt
	exit
fi
bash $S off u5 $G > $O/u5-off.out 2>&1
echo "U5_OFF_DONE $(date +%T)" >> $O/progress.txt
cp /root/kds_seed.json /root/kds_lkp.json
for p in 1 2; do NS=64 DUR=30 bash $S on learn-u5-$p $G > $O/u5-learn$p.out 2>&1; done
echo "U5_LEARN_DONE $(date +%T)" >> $O/progress.txt
bash $S on u5 $G > $O/u5-on.out 2>&1
cat /sys/kernel/debug/kdlock_stats > $O/u5-on-stats.txt
python3 /root/host_fs/kdlock/bench/vm/pcpu.py obj_stock memcg_stock > $O/u5-pcpu.txt
echo "U5_KD_DONE $(date +%T)" >> $O/progress.txt
