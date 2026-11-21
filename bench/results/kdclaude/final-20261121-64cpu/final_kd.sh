#!/bin/bash
# The kd kernel, one boot: two rounds without the daemon; learning (two shortened rounds at 8, 32 and 60 workers with
# 30 s points for the paper cases, then fs_mark until its misses are gone); two rounds with the daemon.
S=$(cd "$(dirname "$0")" && pwd); mkdir -p /root/finalres
for r in 1 2; do bash $S/round.sh off fr$r; done
echo "FINAL_OFF_DONE $(date +%F_%T)" >> /root/finalres/progress.txt
rm -f /root/kds_final.json
for r in 1 2; do bash $S/learn.sh fl$r; done
echo "FINAL_LEARN_DONE $(date +%F_%T)" >> /root/finalres/progress.txt
for r in 1 2; do bash $S/round.sh on fr$r; done
cat /sys/kernel/debug/kdlock_stats > /root/finalres/on-stats.txt
python3 /root/host_fs/kdlock/bench/vm/pcpu.py obj_stock memcg_stock > /root/finalres/pcpu.txt
dmesg | grep -ciE "BUG:|lockup|hung_task|blocked for more|rcu.*stall" > /root/finalres/complaints-count.txt
echo "FINAL_KD_DONE $(date +%F_%T)" >> /root/finalres/progress.txt
