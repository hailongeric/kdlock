#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# sq_ab.sh TAG: SQLite readers (servers.sh sqlite) kd off and kd on, two
# rounds alternating, one daemon with the state learned by servers_on.sh
# (/root/kds_sv.json), published before each delegated pass.
T=${1:?tag}
S=/root/host_fs/kdlock/bench; X=$S/results/kdclaude/realapps-20261124-60cpu; O=/root/real
for r in 1 2; do
	SV_APPS=sqlite bash $X/servers.sh off $T-r$r > /dev/null 2>&1
	(cd /root/host_fs/kdlock/jit || exit 1; setsid nohup /root/kdvenv/bin/python -u kd_daemon.py --state /root/kds_sv.json \
		--allow /root/allow_sv.txt -v > $O/kdd-$T-r$r.log 2>&1 < /dev/null & echo $! > $O/kdd.pid)
	sleep 20
	SV_APPS=sqlite bash $X/servers.sh on $T-r$r > /dev/null 2>&1
	kill -INT $(cat $O/kdd.pid)
	for i in $(seq 90); do pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null || break; sleep 1; done
done
echo "SQAB_DONE $T daemon left $(pgrep -fc '^/root/kdvenv/bin/python -u kd_daemon.py') complaints $(dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU')" >> $O/runs.txt
