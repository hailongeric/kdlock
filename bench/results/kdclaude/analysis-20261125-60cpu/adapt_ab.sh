#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# adapt_ab.sh TAG: on kdall42 (after enter_ab.sh), the mode policy: adaptive (default),
# always delegation mode (kd_adapt 0, as TCLock, which combines whenever a
# waiter has a successor), and leaving delegation only on an empty queue
# (kd_deleg_exit 1). On kdtc1 TCLock was ahead of kd on SQLite at 16-32
# processes, and the entry depth did not matter (enter_ab.sh). SQLite readers
# at 8 16 32 48 60 and will-it-scale lock1 at 8 16 32, two rounds in
# alternating order, 10 s per point.
T=${1:?tag}
X=/root/host_fs/kdlock/bench/results/kdclaude/analysis-20261125-60cpu; O=/root/rh
eval "$(sed -n '/^S=/,/^CASES=/p' $X/rehot_ab.sh | grep -v '^CASES=')"
set_cfg() {
	echo 6 > $P/kd_deleg_enter; echo 3 > $P/kd_deleg_streak; echo 10 > $P/kd_deleg_rehot
	case $1 in
	adapt) echo 1 > $P/kd_adapt; echo 2 > $P/kd_deleg_exit;;
	always) echo 0 > $P/kd_adapt; echo 2 > $P/kd_deleg_exit;;
	exit1) echo 1 > $P/kd_adapt; echo 1 > $P/kd_deleg_exit;;
	esac
}
pass() {	# LABEL
	local c n r
	for c in sqlite lock1; do
		[ $c = sqlite ] && sq_prep
		for n in 8 16 32 48 60; do
			[ $c = lock1 ] && [ $n -gt 32 ] && continue
			snap $O/s0; r=$(run1 $c $n 10); snap $O/s1
			echo "$T $1 $c $n ${r:-0} | $(diffst $O/s0 $O/s1)" >> $O/$T.txt
		done
	done
}
echo "$T start $(uname -r) $(date +%T) pcpu $(pc) complaints $(cx)" >> $O/$T.txt
(cd /root/host_fs/kdlock/jit || exit 1; setsid nohup /root/kdvenv/bin/python -u kd_daemon.py --state /root/kds_rh.json \
	--allow /root/allow_rh.txt -v > $O/$T-kdd.log 2>&1 < /dev/null & echo $! > $O/kdd.pid)
sleep 20
sq_prep; run1 sqlite 60 6 > /dev/null; run1 lock1 32 6 > /dev/null
for r in 1 2; do
	[ $r = 1 ] && CFGS="adapt always exit1" || CFGS="exit1 always adapt"
	for c in $CFGS; do set_cfg $c; pass $c-r$r; done
done
set_cfg adapt
kill -INT $(cat $O/kdd.pid)
for i in $(seq 90); do pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null || break; sleep 1; done
echo "ADAB_DONE $T $(date +%T) pcpu $(pc) daemon left $(pgrep -fc '^/root/kdvenv/bin/python -u kd_daemon.py') complaints $(cx)" >> $O/$T.txt
