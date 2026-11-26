#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# macro2_on.sh TAG: macro2.sh on kdall: kd off (perf profiles at 60), then one
# daemon (allow lists api torture mm lkp paper grid net and those in
# M2_ALLOW, fresh state /root/kds_m2.json), M2_LEARN learning passes
# (default 2) at 16 and 60 (6 s), the measured pass (on). Stops the daemon;
# per-CPU lock bytes before and after.
T=${1:?tag}
S=/root/host_fs/kdlock/bench; X=$S/results/kdclaude/analysis-20261125-60cpu; O=/root/m2; mkdir -p $O
pc() { python3 /root/pcpu.py obj_stock memcg_stock | tr '\n' ' '; }
echo "$T start $(uname -r) $(date +%T) pcpu $(pc)" >> $O/runs.txt
[ "${M2_SKIP_OFF:-0}" = 1 ] || bash $X/macro2.sh off $T
for a in api torture mm lkp paper grid net ${M2_ALLOW:-}; do cat $S/allow/$a.txt; done > /root/allow_m2.txt
rm -f /root/kds_m2.json
(cd /root/host_fs/kdlock/jit || exit 1; setsid nohup /root/kdvenv/bin/python -u kd_daemon.py --state /root/kds_m2.json \
	--allow /root/allow_m2.txt -v > $O/kdd-$T.log 2>&1 < /dev/null & echo $! > $O/kdd.pid)
sleep 5
for i in $(seq ${M2_LEARN:-2}); do MW="16 60" MP=0 M2_S=6 bash $X/macro2.sh learn $T-learn$i; done
bash $X/macro2.sh on $T
kill -INT $(cat $O/kdd.pid)
for i in $(seq 90); do pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null || break; sleep 1; done
echo "M2ON_DONE $T daemon left $(pgrep -fc '^/root/kdvenv/bin/python -u kd_daemon.py') $(grep -m1 ^delegation /sys/kernel/debug/kdlock_stats) pcpu $(pc) complaints $(dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU|Out of memory')" >> $O/runs.txt
