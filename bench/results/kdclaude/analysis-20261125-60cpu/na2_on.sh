#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# na2_on.sh TAG: newapps2.sh on kdall: kd off, then one daemon (allow
# lists api torture mm lkp paper grid net, fresh state /root/kds_na.json),
# two learning passes at 16 and 60 (6 s), the measured pass (on, ksample at
# 60). Stops the daemon; per-CPU lock bytes before and after.
T=${1:?tag}
S=/root/host_fs/kdlock/bench; X=$S/results/kdclaude/analysis-20261125-60cpu; O=/root/newapps; mkdir -p $O
echo "$T start $(uname -r) $(date +%T) pcpu $(python3 /root/pcpu.py obj_stock memcg_stock | tr '\n' ' ')" >> $O/runs2.txt
bash $X/newapps2.sh off $T
for a in api torture mm lkp paper grid net; do cat $S/allow/$a.txt; done > /root/allow_na.txt
rm -f /root/kds_na.json
(cd /root/host_fs/kdlock/jit || exit 1; setsid nohup /root/kdvenv/bin/python -u kd_daemon.py --state /root/kds_na.json \
	--allow /root/allow_na.txt -v > $O/kdd2-$T.log 2>&1 < /dev/null & echo $! > $O/kdd.pid)
sleep 5
for i in 1 2; do NA_WORKERS="16 60" NA_PROF=0 NA_S=6 bash $X/newapps2.sh learn $T-learn$i; done
bash $X/newapps2.sh on $T
kill -INT $(cat $O/kdd.pid)
for i in $(seq 90); do pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null || break; sleep 1; done
echo "NA2ON_DONE $T daemon left $(pgrep -fc '^/root/kdvenv/bin/python -u kd_daemon.py') $(grep -m1 ^delegation /sys/kernel/debug/kdlock_stats) pcpu $(python3 /root/pcpu.py obj_stock memcg_stock | tr '\n' ' ') complaints $(dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU')" >> $O/runs2.txt
