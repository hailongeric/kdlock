#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# rsync_ab.sh TAG: rsync link-dest snapshots (macro2.sh rsync-link) in one boot
# of kdall43: kd off (no daemon, no images), then one daemon (allow lists of
# macro2_on.sh plus fs, fresh state), 4 learning passes, and in 2 alternating
# rounds at 32 and 60 jobs: delegation with the defaults, with writer parking
# off (kd_rwsem_park_drain_ns 0) and with kd_rw_era_session 0. Lines in
# /root/m2/runs.txt; per-CPU lock bytes at the end.
T=${1:?tag}
S=/root/host_fs/kdlock/bench; X=$S/results/kdclaude/analysis-20261125-60cpu; O=/root/m2
P=/sys/module/kernel/parameters
pc() { python3 /root/pcpu.py obj_stock memcg_stock | tr '\n' ' '; }
echo "$T start $(uname -r) $(date +%T) pcpu $(pc)" >> $O/runs.txt
for r in 1 2; do MW="32 60" MP=0 M2_APPS=rsync-link bash $X/macro2.sh off $T-r$r; done
for a in api torture mm lkp paper grid net fs; do cat $S/allow/$a.txt; done > /root/allow_rs.txt
rm -f /root/kds_rs.json
(cd /root/host_fs/kdlock/jit || exit 1; setsid nohup /root/kdvenv/bin/python -u kd_daemon.py --state /root/kds_rs.json \
	--allow /root/allow_rs.txt -v > $O/kdd-$T.log 2>&1 < /dev/null & echo $! > $O/kdd.pid)
sleep 5
for i in 1 2 3 4; do MW="16 60" MP=0 M2_S=6 M2_APPS=rsync-link bash $X/macro2.sh learn $T-learn$i; done
D0=$(cat $P/kd_rwsem_park_drain_ns); E0=$(cat $P/kd_rw_era_session)
for r in 1 2; do
	for v in default nopark noerasess; do
		echo $D0 > $P/kd_rwsem_park_drain_ns; echo $E0 > $P/kd_rw_era_session
		case $v in nopark) echo 0 > $P/kd_rwsem_park_drain_ns;; noerasess) echo 0 > $P/kd_rw_era_session;; esac
		MW="32 60" MP=0 M2_APPS=rsync-link bash $X/macro2.sh $v $T-r$r
	done
done
echo $D0 > $P/kd_rwsem_park_drain_ns; echo $E0 > $P/kd_rw_era_session
kill -INT $(cat $O/kdd.pid)
for i in $(seq 90); do pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null || break; sleep 1; done
echo "RSAB_DONE $T $(date +%T) daemon left $(pgrep -fc '^/root/kdvenv/bin/python -u kd_daemon.py') pcpu $(pc) complaints $(dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU|Out of memory')" >> $O/runs.txt
