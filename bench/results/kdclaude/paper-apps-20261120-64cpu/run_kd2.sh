#!/bin/bash
# run_kd2.sh TAG: second pass on a kdall kernel, one boot. Step 1: off, two learning passes (32 workers, 30 s per
# point) and a third for fs_mark on the three file systems (60 s), on; the allow lists as they are (no paper.txt
# yet). Step 2: with bench/allow/paper.txt added (ALLOW2), a learning pass and "on" again for the cases it is for.
S=$(cd "$(dirname "$0")" && pwd); O=/root/paperres; mkdir -p $O
. $S/set2.sh
export ALLOW="api torture mm lkp"
DUR=8 bash $S/cases.sh off $1 $GROUPS_P > $O/$1-off.out 2>&1
echo "PAPER2_OFF_DONE $1 $(date +%T)" >> $O/progress.txt
for p in 1 2; do NS=32 DUR=30 bash $S/cases.sh on learn-$1-$p $GROUPS_P > $O/$1-learn$p.out 2>&1; done
ONLY='^fsm1d-' NS=32 DUR=60 bash $S/cases.sh on learn-$1-3 fsdir > $O/$1-learn3.out 2>&1
DUR=8 bash $S/cases.sh on $1 $GROUPS_P > $O/$1-on.out 2>&1
cat /sys/kernel/debug/kdlock_stats > $O/$1-on-stats.txt
python3 /root/host_fs/kdlock/bench/vm/pcpu.py obj_stock memcg_stock > $O/$1-pcpu.txt
sync
echo "PAPER2_ON_DONE $1 $(date +%T)" >> $O/progress.txt
# Step 2: lock users added for this round (page cache tree lock, unix socket garbage collector lock).
export ALLOW="api torture mm lkp paper"
X='^(vms-mmap-pread-rand-mt|vms-lru-file-mmap-read-rand|sng-sockfd)$'
for p in 1 2; do ONLY="$X" NS=32 DUR=30 bash $S/cases.sh on learn-$1x-$p vms2 sng2 > $O/$1x-learn.out 2>&1; done
ONLY="$X" DUR=8 bash $S/cases.sh on ${1}x vms2 sng2 > $O/$1x-on.out 2>&1
cat /sys/kernel/debug/kdlock_stats > $O/$1x-on-stats.txt
python3 /root/host_fs/kdlock/bench/vm/pcpu.py obj_stock memcg_stock > $O/$1x-pcpu.txt
echo "PAPER2_DONE $1 $(date +%T)" >> $O/progress.txt
