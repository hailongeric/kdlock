#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# servers_on.sh TAG: servers.sh with delegation: one daemon (allow lists api
# torture mm lkp paper grid net, state /root/kds_sv.json, fresh), two
# learning passes at 16 and 60, then the measured pass (servers.sh on, a
# ksample profile at KSAMPLE). Stops the daemon and checks none is left.
T=${1:?tag}
S=/root/host_fs/kdlock/bench; X=$S/results/kdclaude/realapps-20261124-60cpu
O=/root/real; ST=/root/kds_sv.json
for a in api torture mm lkp paper grid net; do cat $S/allow/$a.txt; done > /root/allow_sv.txt
rm -f $ST
(cd /root/host_fs/kdlock/jit || exit 1; setsid nohup /root/kdvenv/bin/python -u kd_daemon.py --state $ST \
	--allow /root/allow_sv.txt -v > $O/kdd-$T.log 2>&1 < /dev/null & echo $! > $O/kdd.pid)
sleep 5
for i in 1 2; do SV_WORKERS="16 60" SV_S=6 bash $X/servers.sh learn $T-learn$i > /dev/null 2>&1; done
KSAMPLE=${KSAMPLE:-60} bash $X/servers.sh on $T
kill -INT $(cat $O/kdd.pid)
for i in $(seq 90); do pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null || break; sleep 1; done
echo "SVON_DONE $T daemon left $(pgrep -fc '^/root/kdvenv/bin/python -u kd_daemon.py') $(grep -m1 ^delegation /sys/kernel/debug/kdlock_stats) complaints $(dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU')" >> $O/runs.txt
