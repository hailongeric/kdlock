#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# ab_batch.sh TAG on kdnat25: where the spinlock's latency tail comes from.
# File-lock-list nano (ranges, K = 1024), spin, 16, 32 and 64 workers, with
# --latency: kd with kd_batch 4096 (the default), 1024 (TCLock's
# komb_batch_size) and 256, 2 rounds in alternating order; Native and
# TCLock once per round. Needs the bench and comparison modules loaded.
T=${1:?tag}
S=/root/host_fs/kdlock; O=/root/ncs; P=/sys/module/kernel/parameters
pc() { python3 /root/pcpu.py obj_stock memcg_stock | tr '\n' ' '; }
echo "$T start $(uname -r) $(date +%T) pcpu $(pc)" >> $O/$T.txt
[ -e /dev/kdbench ] || { echo "no bench module" >> $O/$T.txt; exit 1; }
(cd $S/jit || exit 1; setsid nohup /root/kdvenv/bin/python -u kd_daemon.py --state "" \
	--allow $S/bench/allow/kd_bench.txt -v > $O/$T-kdd.log 2>&1 < /dev/null & echo $! > $O/kdd.pid)
sleep 5
cd $S/bench
python3 run_nano.py --family spin --backend kd --layout ranges --post 1024 --workers 32 --ms 2000 --warmup-ms 6000 >> $O/$T-warm.jsonl 2>&1
B0=$(cat $P/kd_batch)
tag() { python3 -c "import json, sys
for l in sys.stdin:
    d = json.loads(l); d['variant'] = '$1'; d['round'] = $2; print(json.dumps(d))"; }
for r in 1 2; do
	for b in native tclock; do
		python3 run_nano.py --family spin --backend $b --layout ranges --post 1024 --workers 16 32 64 \
			--ms 2000 --warmup-ms 500 --latency | tag $b $r >> $O/$T.jsonl
	done
	for v in 4096 1024 256; do
		echo $v > $P/kd_batch
		python3 run_nano.py --family spin --backend kd --layout ranges --post 1024 --workers 16 32 64 \
			--ms 2000 --warmup-ms 500 --latency | tag batch$v $r >> $O/$T.jsonl
	done
done
echo $B0 > $P/kd_batch
kill -INT $(cat $O/kdd.pid)
for i in $(seq 90); do pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null || break; sleep 1; done
echo "ABB_DONE $T $(date +%T) batch $(cat $P/kd_batch) pcpu $(pc) complaints $(dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU') daemon left $(pgrep -fc '^/root/kdvenv/bin/python -u kd_daemon.py')" >> $O/$T.txt
