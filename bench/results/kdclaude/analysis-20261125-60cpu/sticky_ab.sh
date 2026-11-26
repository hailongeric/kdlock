#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# sticky_ab.sh TAG: on kdall43, in one boot, hot locks that stay hot
# (kd_deleg_sticky 1, kd_deleg_cool 64: "new") against the rule of kdall42
# (sticky 0, cool 3: "old"). Delegated cases: SQLite readers (8 16 32 48
# 60), will-it-scale lock1 (8 16 32 60), dup1 and mmap1 (16 60), the shared
# UDP socket and futex wait (16 60), FxMark MWRM (32 60); and nano spin and
# mutex with one cache line at 4 8 16 workers, where a delegation that
# starts too easily loses (LOCKS.md). One daemon (allow lists api torture
# mm lkp paper grid net kd_bench, fresh state), three learning passes, two
# rounds in alternating order, 10 s per point (nano 2 s).
T=${1:?tag}
X=/root/host_fs/kdlock/bench/results/kdclaude/analysis-20261125-60cpu
eval "$(sed -n '/^S=/,/^CASES=/p' $X/rehot_ab.sh | grep -v '^CASES=')"
wis1() { (exec 300< /dev/null; cd $A/tclocks/will-it-scale && timeout 120 setarch linux64 -R ./build/${1}_threads -t $2 -s $3 -n 32 2>&1 | grep "^average:" | cut -d: -f2); }
nano1() {	# FAMILY POST N
	(cd $S && python3 run_nano.py --family $1 --backend kd --lines 1 --post $2 --workers $3 --ms 2000 --warmup-ms 500 2>/dev/null |
		tail -1 | python3 -c 'import json,sys; print("%.0f" % (json.loads(sys.stdin.read())["mops"] * 1e6))')
}
run2() {	# CASE N SECONDS
	case $1 in
	dup1|mmap1) wis1 $1 $2 $3;;
	nspin) nano1 spin 64 $2;;
	nmutex) nano1 mutex 256 $2;;
	*) run1 $1 $2 $3;;
	esac
}
pass() {	# LABEL SECONDS LEARN
	local c n r w
	for c in sqlite lock1 dup1 mmap1 udp futexw mwrm nspin nmutex; do
		case $c in
		sqlite) w="8 16 32 48 60"; sq_prep;; lock1) w="8 16 32 60";; mwrm) w="32 60";;
		nspin|nmutex) w="4 8 16";; *) w="16 60";;
		esac
		[ "$3" = learn ] && w="32 60" && case $c in nspin|nmutex) w=16;; esac
		for n in $w; do
			snap $O/s0; r=$(run2 $c $n $2); snap $O/s1
			echo "$T $1 $c $n ${r:-0} | $(diffst $O/s0 $O/s1)" >> $O/$T.txt
		done
	done
}
set_cfg() {
	case $1 in
	old) echo 0 > $P/kd_deleg_sticky; echo 3 > $P/kd_deleg_cool;;
	new) echo 1 > $P/kd_deleg_sticky; echo 64 > $P/kd_deleg_cool;;
	esac
}
echo "$T start $(uname -r) $(date +%T) pcpu $(pc) complaints $(cx)" >> $O/$T.txt
rm -rf /root/kdb && mkdir /root/kdb
rsync -a --exclude="*.o" --exclude=".*" $S /root/host_fs/kdlock/include /root/kdb/
make -C /lib/modules/$(uname -r)/build M=/root/kdb/bench modules > /root/kdb/make.log 2>&1 || { echo "bench build failed" >> $O/$T.txt; exit 1; }
sync; insmod /root/kdb/bench/kd_bench.ko || { echo "insmod kd_bench failed" >> $O/$T.txt; exit 1; }
for a in api torture mm lkp paper grid net kd_bench; do cat $S/allow/$a.txt; done > /root/allow_k43.txt
rm -f /root/kds_k43.json
(cd /root/host_fs/kdlock/jit || exit 1; setsid nohup /root/kdvenv/bin/python -u kd_daemon.py --state /root/kds_k43.json \
	--allow /root/allow_k43.txt -v > $O/$T-kdd.log 2>&1 < /dev/null & echo $! > $O/kdd.pid)
sleep 5
set_cfg new
for i in 1 2 3; do pass learn$i 6 learn; done
echo "$T learned $(date +%T) pcpu $(pc)" >> $O/$T.txt
for r in 1 2; do
	[ $r = 1 ] && CFGS="old new" || CFGS="new old"
	for c in $CFGS; do set_cfg $c; pass $c-r$r ${SB_S:-10}; done
done
set_cfg new
kill -INT $(cat $O/kdd.pid)
for i in $(seq 90); do pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null || break; sleep 1; done
rmmod kd_bench
echo "SBAB_DONE $T $(date +%T) pcpu $(pc) daemon left $(pgrep -fc '^/root/kdvenv/bin/python -u kd_daemon.py') complaints $(cx)" >> $O/$T.txt
