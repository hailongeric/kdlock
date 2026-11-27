#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# ncs2.sh TAG on kdnat24:
#  1. rwlock writers with a non-critical section (rwlock_l08_ncs: list of 8,
#     1536 rounds): kd at 16 32 48 60 workers with the defaults, with
#     kd_deleg_cool 255 and with kd_adapt 0 (always delegate), 2 rounds in
#     alternating order, kd's counters per run (TAG-rw.jsonl).
#  2. Calibration for sections that update two cache lines (array layout,
#     lines 2: two counters in blocks of their own, independent loads):
#     Native, every family, post 128-768, 1-16 workers (TAG-c2.jsonl).
T=${1:?tag}
S=/root/host_fs/kdlock; O=/root/ncs; mkdir -p $O
P=/sys/module/kernel/parameters
pc() { python3 /root/pcpu.py obj_stock memcg_stock | tr '\n' ' '; }
echo "$T start $(uname -r) $(date +%T) pcpu $(pc)" >> $O/$T.txt
if ! [ -e /dev/kdbench ]; then
	for f in spin mutex rwlock rwsem; do insmod /root/tc/$f/*.ko 2>/dev/null; done
	insmod /root/kdbt/bench/kd_bench.ko || { echo "insmod kd_bench failed" >> $O/$T.txt; exit 1; }
fi
sync
(cd $S/jit || exit 1; setsid nohup /root/kdvenv/bin/python -u kd_daemon.py --state "" \
	--allow $S/bench/allow/kd_bench.txt -v > $O/$T-kdd.log 2>&1 < /dev/null & echo $! > $O/kdd.pid)
sleep 5
cd $S/bench
tagged() { python3 -c "import json, sys
for l in sys.stdin:
    d = json.loads(l); d['variant'] = '$1'; d['round'] = $2; print(json.dumps(d))"; }
for f in rwlock spin; do
	python3 run_nano.py --family $f --backend kd --layout list --lines 8 --post 1536 --workers 32 --ms 2000 --warmup-ms 6000 >> $O/$T-warm.jsonl 2>&1
done
C0=$(cat $P/kd_deleg_cool); A0=$(cat $P/kd_adapt)
for r in 1 2; do
	for v in default cool255 adapt0; do
		echo $C0 > $P/kd_deleg_cool; echo $A0 > $P/kd_adapt
		case $v in cool255) echo 255 > $P/kd_deleg_cool;; adapt0) echo N > $P/kd_adapt;; esac
		python3 run_nano.py --family rwlock --backend kd --layout list --lines 8 --post 1536 \
			--workers 16 32 48 60 --ms 2000 --warmup-ms 500 | tagged $v $r >> $O/$T-rw.jsonl
	done
done
echo $C0 > $P/kd_deleg_cool; echo $A0 > $P/kd_adapt
echo "rw done $(date +%T) cool $(cat $P/kd_deleg_cool) adapt $(cat $P/kd_adapt)" >> $O/$T.txt
for f in spin mutex rwlock rwsem; do
	for post in 128 256 384 512 768; do
		python3 run_nano.py --family $f --layout array --lines 2 --backend native --post $post \
			--workers 1 2 3 4 6 8 16 --ms 1000 --warmup-ms 300 | tagged $f-c02 0 >> $O/$T-c2.jsonl
	done
done
kill -INT $(cat $O/kdd.pid)
for i in $(seq 90); do pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null || break; sleep 1; done
echo "NCS2_DONE $T $(date +%T) pcpu $(pc) complaints $(dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU') daemon left $(pgrep -fc '^/root/kdvenv/bin/python -u kd_daemon.py')" >> $O/$T.txt
