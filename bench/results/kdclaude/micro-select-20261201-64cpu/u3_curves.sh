#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# u3_curves.sh native|kd: the selected micro benchmarks (u3-only.txt, an
# extended regex of their IDs: CPU lock share >= 50% in u1) at 1, 8, 16, 32
# and 64 workers, 6 s per
# point, no profile (PN unused), one run per point, tag u3.
#   native  on the native twin (kdnat26), fresh boot
#   kd      on kdall44, fresh boot: kd off; two learning passes at 64
#           workers (10 s, new daemon state); kd on (allow lists api torture
#           mm lkp paper grid net fs ctr)
S=$(cd "$(dirname "$0")" && pwd)/screen.sh
O=/root/lkpres
G="api wis wisp sng vms hackbench futex ebizzy tlbflush unixbench wis2 wisp2 sng2 vms2 perfb"
export ONLY="$(cat $(dirname "$S")/u3-only.txt)"
export ALLOW="api torture mm lkp paper grid net fs ctr"
export NS="1 8 16 32 64" PN=999 DUR=6
if [ "$1" = native ]; then
	bash $S native u3 $G > $O/u3-native.out 2>&1
	echo "U3_NATIVE_DONE $(date +%T)" >> $O/progress.txt
	exit
fi
bash $S off u3 $G > $O/u3-off.out 2>&1
echo "U3_OFF_DONE $(date +%T)" >> $O/progress.txt
rm -f /root/kds_lkp.json
for p in 1 2; do NS=64 DUR=10 bash $S on learn-u3-$p $G > $O/u3-learn$p.out 2>&1; done
echo "U3_LEARN_DONE $(date +%T)" >> $O/progress.txt
bash $S on u3 $G > $O/u3-on.out 2>&1
cat /sys/kernel/debug/kdlock_stats > $O/u3-on-stats.txt
python3 /root/host_fs/kdlock/bench/vm/pcpu.py obj_stock memcg_stock > $O/u3-pcpu.txt
echo "U3_KD_DONE $(date +%T)" >> $O/progress.txt
