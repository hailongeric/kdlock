#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# u3b_kd.sh: the kd half of the curves (u3_curves.sh kd, run instead of it)
# with the learning of the lkp round: two passes of 30 s per case at 64
# workers. In u2 two passes of 10 s left the mmap lock sites handing back
# every section (wis-mmap1: 0 delegated, 2671 handed back; the lkp round
# found that those sites need about a minute of contended load). On kdall44,
# fresh boot: kd off; learning (new daemon state); kd on (allow lists api
# torture mm lkp paper grid net fs ctr). 1, 8, 16, 32 and 64 workers, 6 s
# per point, no profile, one run per point, tag u3. Since 2026-12-01 14:45
# with the changed daemon (deny accounting, build order; commit ac959c33)
# and a seeded state (below).
S=$(cd "$(dirname "$0")" && pwd)/screen.sh
O=/root/lkpres
G="api wis wisp sng vms hackbench futex ebizzy tlbflush unixbench wis2 wisp2 sng2 vms2 perfb"
export ONLY="$(cat $(dirname "$S")/u3-only.txt)"
export ALLOW="api torture mm lkp paper grid net fs ctr"
export NS="1 8 16 32 64" PN=999 DUR=6
bash $S off u3 $G > $O/u3-off.out 2>&1
echo "U3_OFF_DONE $(date +%T)" >> $O/progress.txt
# The daemon's learning is cumulative: start from what this kernel's daemons
# learned before (/root/kds_seed.json: u2's state and the converged mmap1
# state of ../metis-20261201-64cpu section 9, merged), if it is there.
if [ -f /root/kds_seed.json ]; then cp /root/kds_seed.json /root/kds_lkp.json; else rm -f /root/kds_lkp.json; fi
for p in 1 2; do NS=64 DUR=30 bash $S on learn-u3-$p $G > $O/u3-learn$p.out 2>&1; done
echo "U3_LEARN_DONE $(date +%T)" >> $O/progress.txt
bash $S on u3 $G > $O/u3-on.out 2>&1
cat /sys/kernel/debug/kdlock_stats > $O/u3-on-stats.txt
python3 /root/host_fs/kdlock/bench/vm/pcpu.py obj_stock memcg_stock > $O/u3-pcpu.txt
echo "U3_KD_DONE $(date +%T)" >> $O/progress.txt
