#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# fx_ab.sh TAG: after rehot_ab.sh on kdall42, in the same boot: kd off (no
# daemon: delegation off) against kd on (the daemon with rehot_ab.sh's
# converged state) for FxMark MWUM and MWRM and SQLite at 32 48 60, two
# rounds, 10 s per point. Uses rehot_ab.sh's helpers.
T=${1:?tag}
X=/root/host_fs/kdlock/bench/results/kdclaude/analysis-20261125-60cpu; O=/root/rh
eval "$(sed -n '/^S=/,/^CASES=/p' $X/rehot_ab.sh | grep -v '^CASES=')"
pass() {	# LABEL
	local c n r
	for c in mwum mwrm sqlite; do
		[ $c = sqlite ] && sq_prep
		for n in 32 48 60; do
			snap $O/s0; r=$(run1 $c $n 10); snap $O/s1
			echo "$T $1 $c $n ${r:-0} | $(diffst $O/s0 $O/s1)" >> $O/$T.txt
		done
	done
}
echo "$T start $(uname -r) $(date +%T) rehot $(cat $P/kd_deleg_rehot) pcpu $(pc) complaints $(cx)" >> $O/$T.txt
for r in 1 2; do
	pass off-r$r
	(cd /root/host_fs/kdlock/jit || exit 1; setsid nohup /root/kdvenv/bin/python -u kd_daemon.py --state /root/kds_rh.json \
		--allow /root/allow_rh.txt -v >> $O/$T-kdd.log 2>&1 < /dev/null & echo $! > $O/kdd.pid)
	sleep 20; run1 mwum 60 8 > /dev/null; run1 mwrm 60 8 > /dev/null
	pass on-r$r
	kill -INT $(cat $O/kdd.pid)
	for i in $(seq 90); do pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null || break; sleep 1; done
done
echo "FXAB_DONE $T $(date +%T) pcpu $(pc) daemon left $(pgrep -fc '^/root/kdvenv/bin/python -u kd_daemon.py') complaints $(cx)" >> $O/$T.txt
