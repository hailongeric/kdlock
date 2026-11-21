#!/bin/bash
# run_native.sh TAG: the cases on the native twin, 4-60 workers (cases.sh), and Psearchy with -m 512.
S=$(cd "$(dirname "$0")" && pwd); O=/root/paperres; mkdir -p $O
. $S/set.sh
DUR=8 bash $S/cases.sh native $1 $GROUPS_P > $O/$1-native.out 2>&1
PS_VARIANTS=m512 WORKERS="4 8 16 32" bash $S/../plain-20261119-64cpu/ivm_apps.sh native $1 psearchy > $O/$1-ps-native.out 2>&1
echo "PAPER_NATIVE_DONE $1 $(date +%T)" >> $O/progress.txt
