#!/bin/bash
# kdall25: where and how sections complete inside a region (the three sites that showed done_in_region).
PA=/root/host_fs/kdlock/bench/results/kdclaude/paper-apps-20261120-64cpu; O=/root/paperres
export ALLOW="api torture mm lkp paper"
X='^(vms-mmap-pread-rand-mt|fsm1d-tmpfs|sng-shm)$'
for p in 1 2 3; do ONLY="$X" NS=32 PN=999 DUR=20 bash $PA/cases.sh on dr$p fsdir vms2 sng > $O/dr.out 2>&1; done
grep -h "completed inside a region" $O/kdd-dr1.log $O/kdd-dr2.log $O/kdd-dr3.log | sed "s/site 0x[0-9a-f]*: //" | sort | uniq -c | sort -rn | head -12 > $O/dr-summary.txt
grep -E "^(done_in_region|hb_region|delegated) " /sys/kernel/debug/kdlock_stats | tr "\n" " " >> $O/dr-summary.txt
echo >> $O/dr-summary.txt; echo "K25_EXP_DONE $(date +%T)" >> /root/plainprof/progress.txt
