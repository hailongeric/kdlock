#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# exim_ab.sh TAG: Exim enqueue (macro2.sh exim) on kdall43: one daemon
# (allow lists api torture mm lkp paper grid net, fresh state), a long
# learning phase (its open and rename sections in the spool directory reach
# many paths: 12 passes), then kd off (daemon stopped, delegation off) and
# kd on in two rounds of alternating order at 8 16 32 48 60 clients.
T=${1:?tag}
S=/root/host_fs/kdlock/bench; X=$S/results/kdclaude/analysis-20261125-60cpu; O=/root/m2; mkdir -p $O
pc() { python3 /root/pcpu.py obj_stock memcg_stock | tr '\n' ' '; }
dstart() {
	(cd /root/host_fs/kdlock/jit || exit 1; setsid nohup /root/kdvenv/bin/python -u kd_daemon.py --state /root/kds_ex.json \
		--allow /root/allow_m2.txt -v >> $O/kdd-$T.log 2>&1 < /dev/null & echo $! > $O/kdd.pid)
	sleep 15
}
dstop() {
	kill -INT $(cat $O/kdd.pid)
	for i in $(seq 90); do pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null || break; sleep 1; done
}
echo "$T start $(uname -r) $(date +%T) pcpu $(pc)" >> $O/runs.txt
for a in api torture mm lkp paper grid net; do cat $S/allow/$a.txt; done > /root/allow_m2.txt
rm -f /root/kds_ex.json
dstart
for i in $(seq 12); do MW="60" MP=0 EXIM_S=4 M2_APPS=exim bash $X/macro2.sh learn $T-learn$i; done
for i in 1 2 3; do MW="16 32" MP=0 EXIM_S=4 M2_APPS=exim bash $X/macro2.sh learn $T-learnb$i; done
dstop
for r in 1 2; do
	if [ $r = 1 ]; then
		M2_APPS=exim MP=0 bash $X/macro2.sh off $T-r$r; dstart; M2_APPS=exim MP=0 bash $X/macro2.sh on $T-r$r; dstop
	else
		dstart; M2_APPS=exim MP=0 bash $X/macro2.sh on $T-r$r; dstop; M2_APPS=exim MP=0 bash $X/macro2.sh off $T-r$r
	fi
done
echo "EXAB_DONE $T $(date +%T) pcpu $(pc) daemon left $(pgrep -fc '^/root/kdvenv/bin/python -u kd_daemon.py') complaints $(dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU|Out of memory')" >> $O/runs.txt
