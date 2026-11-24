#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# prof_daemon.sh TAG: prof_pass.sh with delegation in force from the first
# second. A daemon started by the benchmark scripts rebuilds every known
# site first (2-6 s each), and until its image is back a site runs plain;
# so here one daemon is started with the converged state of analysis.sh,
# the profiles wait until it has published every site, and the benchmark
# scripts run in mode "off" (they leave the running daemon alone).
TAG=${1:?tag}
S=$(cd "$(dirname "$0")" && pwd)
ST=/root/kds_da.json L=/root/da/kdd-$TAG.log
n=$(python3 -c "import json; print(len(json.load(open('$ST'))['sites']))")
(cd /root/host_fs/kdlock/jit || exit 1; setsid nohup /root/kdvenv/bin/python -u kd_daemon.py --state $ST \
	--allow /root/allow_da.txt -v > $L 2>&1 < /dev/null & echo $! > /root/da/kdd.pid)
for i in $(seq 300); do [ $(grep -c "instructions," $L) -ge $n ] && break; sleep 1; done
echo "$TAG: $n sites, $(grep -c "instructions," $L) published after $i s" >> /root/da/$TAG.done
bash $S/prof_pass.sh off $TAG
kill -INT $(cat /root/da/kdd.pid); sleep 5
echo "PD_DONE $(date +%T)" >> /root/da/$TAG.done
