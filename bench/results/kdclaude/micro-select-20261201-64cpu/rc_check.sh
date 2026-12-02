#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# rc_check.sh TAG: the translator with every region exit a frontier
# (pcpu_near_depth null, commit b624c2bd) on the cases whose sections were
# handed back with a per-CPU region open before (README section 5: brk,
# mmap, munmap, vma_prepare, unlinkat, epoll ctl, signal delivery), on
# kdall44 in a fresh boot: kd off, two learning passes (10 s), kd on, 64
# workers, 6 s, the seeded daemon state. Counters per point (screen.sh),
# the daemon log's region reports. Output in /root/lkpres, tag TAG.
T=${1:?tag}
S=$(cd "$(dirname "$0")" && pwd)/screen.sh
O=/root/lkpres
G="wis wisp perfb wis2"
export ONLY='^(wis-brk1|wis-mmap1|wis-mmap2|wis-unlink1|wis-signal1|pbe-ctl|wisp-mmap1)$'
export ALLOW="api torture mm lkp paper grid net fs ctr"
export NS=64 PN=999 DUR=6
bash $S off $T $G > $O/$T-off.out 2>&1
cp /root/kds_seed.json /root/kds_lkp.json
for p in 1 2; do DUR=10 bash $S on learn-$T-$p $G > $O/$T-learn$p.out 2>&1; done
bash $S on $T $G > $O/$T-on.out 2>&1
for f in learn-$T-1 learn-$T-2 $T; do
	echo "$f region-open reports $(grep -c 'region open' $O/kdd-$f.log) region frontiers $(grep -c 'per-CPU frontier' $O/kdd-$f.log)"
done > $O/$T-regions.txt
python3 /root/host_fs/kdlock/bench/vm/pcpu.py obj_stock memcg_stock >> $O/$T-regions.txt
echo "RC_DONE $T $(date +%T)" >> $O/progress.txt
