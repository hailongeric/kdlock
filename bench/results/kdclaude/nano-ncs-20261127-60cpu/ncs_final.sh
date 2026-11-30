#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# ncs_final.sh TAG on the native twin (kdnat25): the file-lock-list nano
# benchmark (ranges, K = 1024) as the settled nano benchmark.
#  1. Build and load TCLock and ShflLock (spin, mutex, rwlock, rwsem) and the
#     bench module; a smoke run of ShflLock's mutex, rwlock and rwsem.
#  2. Throughput: Native, kd, TCLock, ShflLock alternating at every point,
#     1-64 workers on a CPU each, then 80, 96 and 128 workers on the 64 CPUs
#     (TCLock and ShflLock's mutex and rwsem left out there: they need a CPU
#     per task; RWAQM oversubscribed gave soft lockups).
#  3. Latency (run_grid --latency) at 8, 16, 32, 64, 80, 96, 128 workers.
#  4. Cache lines per operation (ncs_pmu.sh) at 16 and 64 workers.
#  5. Ablation of kd at 8, 16, 32, 64 workers: without the session
#     prefetches (kd_prefetch 0), without NUMA order (kd_numa 0), without
#     both, without sticky hot locks (kd_deleg_sticky 0), always delegating
#     (kd_adapt 0); then plain only (the daemon stopped, so delegation off).
# 2 s per run after 0.5 s warm-up, one round. Lines in /root/ncs/TAG*.
T=${1:?tag}
S=/root/host_fs/kdlock; X=$S/bench/results/kdclaude/nano-ncs-20261127-60cpu; O=/root/ncs; mkdir -p $O
K=/mnt/kdlock-builds/kda/outnat3; P=/sys/module/kernel/parameters
pc() { python3 /root/pcpu.py obj_stock memcg_stock | tr '\n' ' '; }
cx() { dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU'; }
echo "$T start $(uname -r) $(date +%T) pcpu $(pc) complaints $(cx)" >> $O/$T.txt
rmmod kd_bench 2>/dev/null
for m in tclock_shfl_backend_km tclock_rwsem_backend_km tclock_rwlock_backend_km tclock_mutex_backend_km tclock_backend_km; do rmmod $m 2>/dev/null; done
bash $S/bench/vm/tcbuild.sh $K > $O/$T-build.txt 2>&1 || { echo "build failed" >> $O/$T.txt; exit 1; }
for f in spin mutex rwlock rwsem shfl; do insmod /root/tc/$f/*.ko || { echo "insmod $f failed" >> $O/$T.txt; exit 1; }; done
insmod /root/kdbt/bench/kd_bench.ko || { echo "insmod kd_bench failed" >> $O/$T.txt; exit 1; }
sync
cd $S/bench
for f in spin mutex rwlock rwsem; do
	python3 run_nano.py --family $f --backend shfllock --layout ranges --post 1024 --workers 1 4 16 --ms 500 --warmup-ms 100 >> $O/$T-smoke.jsonl 2>&1
done
echo "smoke $(date +%T) ok $(grep -c '"ok": true' $O/$T-smoke.jsonl) not ok $(grep -c '"ok": false' $O/$T-smoke.jsonl) complaints $(cx)" >> $O/$T.txt
(cd $S/jit || exit 1; setsid nohup /root/kdvenv/bin/python -u kd_daemon.py --state "" \
	--allow $S/bench/allow/kd_bench.txt -v > $O/$T-kdd.log 2>&1 < /dev/null & echo $! > $O/kdd.pid)
sleep 5
for f in spin mutex rwlock rwsem; do
	python3 run_nano.py --family $f --backend kd --layout ranges --post 1024 --workers 32 --ms 2000 --warmup-ms 6000 >> $O/$T-warm.jsonl 2>&1
done
PR="spin_rg_p1024 mutex_rg_p1024 rwlock_rg_p1024 rwsem_rg_p1024"
B4="native kd tclock shfllock"
# 2. throughput
python3 run_grid.py --backends $B4 --profiles $PR --workers 1 2 4 6 8 10 12 16 20 24 28 32 40 48 56 64 \
	--rounds 1 --ms 2000 --warmup-ms 500 --out $O/$T.jsonl > $O/$T.out 2>&1
echo "grid exit $? $(date +%T) complaints $(cx)" >> $O/$T.txt
python3 run_grid.py --backends $B4 --profiles $PR --workers 80 96 128 --max-cpus 64 \
	--rounds 1 --ms 2000 --warmup-ms 500 --out $O/$T.jsonl >> $O/$T.out 2>&1
echo "oversub exit $? $(date +%T) complaints $(cx)" >> $O/$T.txt
# 3. latency
python3 run_grid.py --backends $B4 --profiles $PR --workers 8 16 32 64 80 96 128 --max-cpus 64 --latency \
	--rounds 1 --ms 2000 --warmup-ms 500 --out $O/$T-lat.jsonl > $O/$T-lat.out 2>&1
echo "latency exit $? $(date +%T) complaints $(cx)" >> $O/$T.txt
# 4. cache lines
PMU_WORKERS="16 64" bash $X/ncs_pmu.sh $T
echo "pmu done $(date +%T) complaints $(cx)" >> $O/$T.txt
# 5. ablation
tag() { python3 -c "import json, sys
for l in sys.stdin:
    d = json.loads(l); d['variant'] = '$1'; print(json.dumps(d))"; }
P0=$(cat $P/kd_prefetch); N0=$(cat $P/kd_numa); S0=$(cat $P/kd_deleg_sticky); A0=$(cat $P/kd_adapt)
for f in spin mutex rwlock rwsem; do
	for v in full noprefetch nonuma noprefetch_nonuma nosticky always; do
		echo $P0 > $P/kd_prefetch; echo $N0 > $P/kd_numa; echo $S0 > $P/kd_deleg_sticky; echo $A0 > $P/kd_adapt
		case $v in
		noprefetch) echo N > $P/kd_prefetch;;
		nonuma) echo N > $P/kd_numa;;
		noprefetch_nonuma) echo N > $P/kd_prefetch; echo N > $P/kd_numa;;
		nosticky) echo N > $P/kd_deleg_sticky;;
		always) echo N > $P/kd_adapt;;
		esac
		python3 run_nano.py --family $f --backend kd --layout ranges --post 1024 --workers 8 16 32 64 \
			--ms 2000 --warmup-ms 500 | tag $v >> $O/$T-abl.jsonl
	done
done
echo $P0 > $P/kd_prefetch; echo $N0 > $P/kd_numa; echo $S0 > $P/kd_deleg_sticky; echo $A0 > $P/kd_adapt
kill -INT $(cat $O/kdd.pid)
for i in $(seq 90); do pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null || break; sleep 1; done
for f in spin mutex rwlock rwsem; do
	python3 run_nano.py --family $f --backend kd --layout ranges --post 1024 --workers 8 16 32 64 \
		--ms 2000 --warmup-ms 500 | tag plain >> $O/$T-abl.jsonl
done
echo "FINAL_DONE $T $(date +%T) params $(cat $P/kd_prefetch) $(cat $P/kd_numa) $(cat $P/kd_deleg_sticky) $(cat $P/kd_adapt) pcpu $(pc) complaints $(cx) daemon left $(pgrep -fc '^/root/kdvenv/bin/python -u kd_daemon.py')" >> $O/$T.txt
