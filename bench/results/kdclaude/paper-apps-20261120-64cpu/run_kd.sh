#!/bin/bash
# run_kd.sh TAG: the cases on a kdall kernel, one boot: off; discover at 60 workers (empty allow list); two learning
# passes at 32 workers with 30 s per point; on. Psearchy with -m 512 off and on.
S=$(cd "$(dirname "$0")" && pwd); O=/root/paperres; mkdir -p $O
. $S/set.sh
I=$S/../plain-20261119-64cpu/ivm_apps.sh
DUR=8 bash $S/cases.sh off $1 $GROUPS_P > $O/$1-off.out 2>&1
PS_VARIANTS=m512 WORKERS="4 8 16 32" bash $I off $1 psearchy > $O/$1-ps-off.out 2>&1
echo "PAPER_OFF_DONE $1 $(date +%T)" >> $O/progress.txt
NS=60 DUR=8 bash $S/cases.sh discover $1 $GROUPS_P > $O/$1-discover.out 2>&1
echo "PAPER_DISCOVER_DONE $1 $(date +%T)" >> $O/progress.txt
for p in 1 2; do NS=32 DUR=30 bash $S/cases.sh on learn-$1-$p $GROUPS_P > $O/$1-learn$p.out 2>&1; done
DUR=8 bash $S/cases.sh on $1 $GROUPS_P > $O/$1-on.out 2>&1
PS_VARIANTS=m512 WORKERS="16 32" bash $I on $1-learn psearchy > $O/$1-ps-learn.out 2>&1
PS_VARIANTS=m512 WORKERS="4 8 16 32" bash $I on $1 psearchy > $O/$1-ps-on.out 2>&1
cat /sys/kernel/debug/kdlock_stats > $O/$1-on-stats.txt
python3 /root/host_fs/kdlock/bench/vm/pcpu.py obj_stock memcg_stock > $O/$1-pcpu.txt
echo "PAPER_KD_DONE $1 $(date +%T)" >> $O/progress.txt
