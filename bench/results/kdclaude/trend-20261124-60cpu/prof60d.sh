#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# prof60d.sh TAG: prof60.sh with delegation in force from the first second
# (deleg-analysis-20261123-64cpu/prof_daemon.sh at 60 workers). Two learning
# passes at 60 workers with the state /root/kds_pd.json, then one daemon is
# started with it, the profiles wait until it has published every site, and
# the benchmark scripts run in mode "off" (they leave the running daemon
# alone). A daemon started per benchmark (prof60.sh on) publishes its sites
# only after 2-6 s each, so its profiles show plain mode.
TAG=${1:?tag}
S=$(cd "$(dirname "$0")" && pwd); R=$S/..
. $R/final-20261121-64cpu/set.sh
AL=/root/host_fs/kdlock/bench/allow
for a in api torture mm lkp paper grid net; do cat $AL/$a.txt; done > /root/allow_pd.txt
export KD_ALLOW=/root/allow_pd.txt KD_STATE=/root/kds_pd.json LDB_VARIANTS=ivm \
	WIS_TESTS="mmap1 mmap2 brk1 lock1" ONLY='^fio-randwrite-shared$' UDP_S=8 FUTEX_S=8
O=/root/tr; mkdir -p $O
for i in 1 2; do
	WORKERS=60 bash $R/appgrid-20261118-64cpu/app_grid.sh on $TAG-learn$i wis fxmark apache udp futex > $O/$TAG-learn$i.out 2>&1
	WORKERS=60 bash $R/plain-20261119-64cpu/ivm_apps.sh on $TAG-learn$i leveldb >> $O/$TAG-learn$i.out 2>&1
	NS=60 PN=999 bash $R/paper-apps-20261120-64cpu/cases.sh on $TAG-learn$i fio >> $O/$TAG-learn$i.out 2>&1
done
L=$O/kdd-$TAG.log
n=$(python3 -c "import json; print(len(json.load(open('$KD_STATE'))['sites']))")
(cd /root/host_fs/kdlock/jit || exit 1; setsid nohup /root/kdvenv/bin/python -u kd_daemon.py --state $KD_STATE \
	--allow $KD_ALLOW -v > $L 2>&1 < /dev/null & echo $! > $O/kdd.pid)
for i in $(seq 400); do [ $(grep -c "instructions," $L) -ge $n ] && break; sleep 1; done
echo "$TAG: $n sites, $(grep -c "instructions," $L) published after $i s" >> $O/$TAG.done
bash $S/prof60.sh off $TAG-d
kill -INT $(cat $O/kdd.pid); sleep 5
echo "PD_DONE $(date +%T)" >> $O/$TAG.done
