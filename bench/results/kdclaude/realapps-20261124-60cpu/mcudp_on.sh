#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# mcudp_on.sh TAG: mcudp.sh with delegation: one daemon (allow lists api
# torture mm lkp paper grid net, state /root/kds_mc.json, fresh), two
# learning passes at 24 and 48 threads, then the measured pass (mcudp.sh on,
# profile at KSAMPLE). Stops the daemon and checks that none is left.
T=${1:?tag}
S=/root/host_fs/kdlock/bench; X=$S/results/kdclaude/realapps-20261124-60cpu
O=/root/real; ST=/root/kds_mc.json
for a in api torture mm lkp paper grid net; do cat $S/allow/$a.txt; done > /root/allow_mc.txt
# MC_EXTRA_ALLOW: more allow-list patterns for this run (one per word).
for x in $MC_EXTRA_ALLOW; do echo $x; done >> /root/allow_mc.txt
rm -f $ST
(cd /root/host_fs/kdlock/jit || exit 1; setsid nohup /root/kdvenv/bin/python -u kd_daemon.py --state $ST \
	--allow /root/allow_mc.txt -v > $O/kdd-$T.log 2>&1 < /dev/null & echo $! > $O/kdd.pid)
sleep 5
for i in 1 2; do MC_WORKERS="24 48" bash $X/mcudp.sh learn $T-learn$i > /dev/null 2>&1; done
KSAMPLE=${KSAMPLE:-48} bash $X/mcudp.sh on $T
kill -INT $(cat $O/kdd.pid)
for i in $(seq 90); do pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null || break; sleep 1; done
echo "MCON_DONE $T daemon left $(pgrep -fc '^/root/kdvenv/bin/python -u kd_daemon.py') $(grep -m1 ^delegation /sys/kernel/debug/kdlock_stats) complaints $(dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU')" >> $O/runs.txt
