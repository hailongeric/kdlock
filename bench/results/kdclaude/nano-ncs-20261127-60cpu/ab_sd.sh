#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# ab_sd.sh TAG on kdnat25: kd_deleg_sticky_depth 1, 2, 3 in the switch-over
# region of the file-lock-list nano benchmark (ranges, K = 1024), spin and
# mutex at 6-24 workers, 2 rounds in alternating order, Native per round.
# Builds and loads the comparison and bench modules first.
T=${1:?tag}
S=/root/host_fs/kdlock; O=/root/ncs; mkdir -p $O; P=/sys/module/kernel/parameters
K=/mnt/kdlock-builds/kda/outnat3
pc() { python3 /root/pcpu.py obj_stock memcg_stock | tr '\n' ' '; }
echo "$T start $(uname -r) $(date +%T) pcpu $(pc)" >> $O/$T.txt
rmmod kd_bench 2>/dev/null
for m in tclock_shfl_backend_km tclock_rwsem_backend_km tclock_rwlock_backend_km tclock_mutex_backend_km tclock_backend_km; do rmmod $m 2>/dev/null; done
bash $S/bench/vm/tcbuild.sh $K > $O/$T-build.txt 2>&1 || { echo "build failed" >> $O/$T.txt; exit 1; }
for f in spin mutex rwlock rwsem shfl; do insmod /root/tc/$f/*.ko || { echo "insmod $f failed" >> $O/$T.txt; exit 1; }; done
insmod /root/kdbt/bench/kd_bench.ko || { echo "insmod kd_bench failed" >> $O/$T.txt; exit 1; }
(cd $S/jit || exit 1; setsid nohup /root/kdvenv/bin/python -u kd_daemon.py --state "" \
	--allow $S/bench/allow/kd_bench.txt -v > $O/$T-kdd.log 2>&1 < /dev/null & echo $! > $O/kdd.pid)
sleep 5
cd $S/bench
for f in spin mutex; do
	python3 run_nano.py --family $f --backend kd --layout ranges --post 1024 --workers 32 --ms 2000 --warmup-ms 6000 >> $O/$T-warm.jsonl 2>&1
done
D0=$(cat $P/kd_deleg_sticky_depth)
tag() { python3 -c "import json, sys
for l in sys.stdin:
    d = json.loads(l); d['variant'] = '$1'; d['round'] = $2; print(json.dumps(d))"; }
for r in 1 2; do
	for f in spin mutex; do
		python3 run_nano.py --family $f --backend native --layout ranges --post 1024 --workers 6 8 10 12 16 24 \
			--ms 2000 --warmup-ms 500 | tag native $r >> $O/$T.jsonl
		for d in 1 2 3; do
			echo $d > $P/kd_deleg_sticky_depth
			python3 run_nano.py --family $f --backend kd --layout ranges --post 1024 --workers 6 8 10 12 16 24 \
				--ms 2000 --warmup-ms 500 | tag sd$d $r >> $O/$T.jsonl
		done
	done
done
echo $D0 > $P/kd_deleg_sticky_depth
kill -INT $(cat $O/kdd.pid)
for i in $(seq 90); do pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null || break; sleep 1; done
echo "ABSD_DONE $T $(date +%T) depth $(cat $P/kd_deleg_sticky_depth) pcpu $(pc) complaints $(dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU') daemon left $(pgrep -fc '^/root/kdvenv/bin/python -u kd_daemon.py')" >> $O/$T.txt
