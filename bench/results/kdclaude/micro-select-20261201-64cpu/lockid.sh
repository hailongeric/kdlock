#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# lockid.sh: which kernel lock each candidate of the reduced set contends
# on (lockid-only.txt: CPU lock share >= 90% and native throughput at 64
# workers at most half of its peak), from a profile with call chains at 64
# workers (screen.sh with PROFG). Native twin kdnat26. Tag lk1, profiles in
# /root/lkpres/prof/lk1-native-ID.txt.
S=$(cd "$(dirname "$0")" && pwd)/screen.sh
O=/root/lkpres
export ONLY="$(cat $(dirname "$S")/lockid-only.txt)" PROFG=1 NS=64 PN=64 DUR=6
bash $S native lk1 api wis wisp vms perfb wis2 wisp2 vms2 > $O/lk1-native.out 2>&1
echo "LK1_DONE $(date +%T)" >> $O/progress.txt
