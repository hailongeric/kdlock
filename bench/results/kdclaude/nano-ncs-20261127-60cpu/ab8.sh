#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# ab8.sh TAG on kdnat24: kd in the switch-over region of the file-lock-list
# nano benchmark (ranges, K = 1024), 6-24 workers, every family, with the
# defaults, kd_deleg_sticky 0, kd_deleg_enter 10 and kd_deleg_enter_sleep 6,
# in alternating order, 2 rounds; Native once per round as the reference.
# Needs the bench module with the ranges layout loaded (ncs_rg.sh).
T=${1:?tag}
S=/root/host_fs/kdlock; O=/root/ncs; P=/sys/module/kernel/parameters
pc() { python3 /root/pcpu.py obj_stock memcg_stock | tr '\n' ' '; }
echo "$T start $(uname -r) $(date +%T) pcpu $(pc)" >> $O/$T.txt
[ -e /dev/kdbench ] || { echo "no bench module" >> $O/$T.txt; exit 1; }
(cd $S/jit || exit 1; setsid nohup /root/kdvenv/bin/python -u kd_daemon.py --state "" \
	--allow $S/bench/allow/kd_bench.txt -v > $O/$T-kdd.log 2>&1 < /dev/null & echo $! > $O/kdd.pid)
sleep 5
cd $S/bench
for f in spin mutex rwlock rwsem; do
	python3 run_nano.py --family $f --backend kd --layout ranges --post 1024 --workers 32 --ms 2000 --warmup-ms 6000 >> $O/$T-warm.jsonl 2>&1
done
S0=$(cat $P/kd_deleg_sticky); E0=$(cat $P/kd_deleg_enter); ES0=$(cat $P/kd_deleg_enter_sleep)
tag() { python3 -c "import json, sys
for l in sys.stdin:
    d = json.loads(l); d['variant'] = '$1'; d['round'] = $2; print(json.dumps(d))"; }
for r in 1 2; do
	for f in spin mutex rwlock rwsem; do
		python3 run_nano.py --family $f --backend native --layout ranges --post 1024 --workers 6 8 10 12 16 24 \
			--ms 2000 --warmup-ms 500 | tag native $r >> $O/$T.jsonl
		for v in default sticky0 enter10 sleep6; do
			echo $S0 > $P/kd_deleg_sticky; echo $E0 > $P/kd_deleg_enter; echo $ES0 > $P/kd_deleg_enter_sleep
			case $v in sticky0) echo N > $P/kd_deleg_sticky;; enter10) echo 10 > $P/kd_deleg_enter;; sleep6) echo 6 > $P/kd_deleg_enter_sleep;; esac
			python3 run_nano.py --family $f --backend kd --layout ranges --post 1024 --workers 6 8 10 12 16 24 \
				--ms 2000 --warmup-ms 500 | tag $v $r >> $O/$T.jsonl
		done
	done
done
echo $S0 > $P/kd_deleg_sticky; echo $E0 > $P/kd_deleg_enter; echo $ES0 > $P/kd_deleg_enter_sleep
kill -INT $(cat $O/kdd.pid)
for i in $(seq 90); do pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null || break; sleep 1; done
echo "AB8_DONE $T $(date +%T) params $(cat $P/kd_deleg_sticky) $(cat $P/kd_deleg_enter) $(cat $P/kd_deleg_enter_sleep) pcpu $(pc) complaints $(dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU') daemon left $(pgrep -fc '^/root/kdvenv/bin/python -u kd_daemon.py')" >> $O/$T.txt
