#!/bin/bash
# learn.sh TAG: a learning pass with the daemon: every case at 8, 32 and 60 workers (the paper cases 30 s per point),
# then fs_mark in one directory ten times at 32 and 60 workers (its rare maple tree paths).
TAG=${1:?tag}
S=$(cd "$(dirname "$0")" && pwd); R=$S/..
. $S/set.sh
export WORKERS="8 32 60" NS="8 32 60" DUR=30
AL=/root/host_fs/kdlock/bench/allow
for a in $ALLOW; do cat $AL/$a.txt; done > $KD_ALLOW
bash $R/appgrid-20261118-64cpu/app_grid.sh on $TAG wis fxmark metis psearchy apache > /root/finalres/$TAG-grid.out 2>&1
WORKERS="8 32" bash $R/plain-20261119-64cpu/ivm_apps.sh on $TAG leveldb > /root/finalres/$TAG-ldb.out 2>&1
bash $R/paper-apps-20261120-64cpu/cases.sh on $TAG $GROUPS_F > /root/finalres/$TAG-cases.out 2>&1
ONLY='^fsm1d-tmpfs$' NS="32 60 32 60 32 60 32 60 32 60" DUR=6 bash $R/paper-apps-20261120-64cpu/cases.sh on $TAG-fsm fsdir > /root/finalres/$TAG-fsm.out 2>&1
echo "LEARN_DONE $TAG $(date +%F_%T)" >> /root/finalres/progress.txt
