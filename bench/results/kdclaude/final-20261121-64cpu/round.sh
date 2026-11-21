#!/bin/bash
# round.sh MODE TAG: one round of every case of the final table at 14 worker counts.
#   MODE native | off | on;  TAG is the round's name (fr1, fr2; learning passes fl1, fl2)
# The application grid's benchmarks (will-it-scale lock1 mmap1 mmap2 brk1 page_fault1-3, FxMark MWRM and MRDM, Metis
# wrmem, Psearchy, Apache), LevelDB readrandom in the IntervalVM configuration (8 GB database, the saved copy), and the
# paper cases of cases.sh. Results: /root/appgrid/runs.txt, /root/plainprof/ivm-runs.txt, /root/paperres/screen.txt.
MODE=${1:?mode}; TAG=${2:?tag}
S=$(cd "$(dirname "$0")" && pwd); R=$S/..
. $S/set.sh
AL=/root/host_fs/kdlock/bench/allow
for a in $ALLOW; do cat $AL/$a.txt; done > $KD_ALLOW
mkdir -p /root/finalres
bash $R/appgrid-20261118-64cpu/app_grid.sh $MODE $TAG wis fxmark metis psearchy apache > /root/finalres/$TAG-$MODE-grid.out 2>&1
bash $R/plain-20261119-64cpu/ivm_apps.sh $MODE $TAG leveldb > /root/finalres/$TAG-$MODE-ldb.out 2>&1
bash $R/paper-apps-20261120-64cpu/cases.sh $MODE $TAG $GROUPS_F > /root/finalres/$TAG-$MODE-cases.out 2>&1
echo "ROUND_DONE $TAG $MODE $(date +%F_%T)" >> /root/finalres/progress.txt
