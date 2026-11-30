#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# ncs_rg.sh TAG on kdnat24: the file-lock-list workload (KDB_LAYOUT_RANGES)
# as a nano benchmark. Rebuilds and reloads the bench module, a smoke run
# per backend, then run_grid.py --profiles ranges with Native, kd, TCLock
# (and ShflLock for spin), alternating at every point, 15 worker counts,
# 2 s after 0.5 s warm-up. The daemon delegates the bench module only.
# RG_SPIN, RG_OTHER: other profile lists (rg2: K = 1024).
T=${1:?tag}
S=/root/host_fs/kdlock; O=/root/ncs; mkdir -p $O
K=/mnt/kdlock-builds/kda/outnat3
W=${RG_WORKERS:-"1 2 4 6 8 10 12 16 20 24 28 32 40 48 60"}
pc() { python3 /root/pcpu.py obj_stock memcg_stock | tr '\n' ' '; }
echo "$T start $(uname -r) $(date +%T) pcpu $(pc)" >> $O/$T.txt
rmmod kd_bench 2>/dev/null
for m in tclock_rwsem_backend_km tclock_rwlock_backend_km tclock_mutex_backend_km tclock_backend_km; do rmmod $m 2>/dev/null; done
bash $S/bench/vm/tcbuild.sh $K > $O/$T-build.txt 2>&1 || { echo "build failed" >> $O/$T.txt; exit 1; }
for f in spin mutex rwlock rwsem; do insmod /root/tc/$f/*.ko || { echo "insmod $f failed" >> $O/$T.txt; exit 1; }; done
insmod /root/kdbt/bench/kd_bench.ko || { echo "insmod kd_bench failed" >> $O/$T.txt; exit 1; }
sync
cd $S/bench
for b in native tclock shfllock; do
	python3 run_nano.py --family spin --backend $b --layout ranges --post 0 --workers 1 4 --ms 500 --warmup-ms 100 >> $O/$T-smoke.jsonl 2>&1
done
(cd $S/jit || exit 1; setsid nohup /root/kdvenv/bin/python -u kd_daemon.py --state "" \
	--allow $S/bench/allow/kd_bench.txt -v > $O/$T-kdd.log 2>&1 < /dev/null & echo $! > $O/kdd.pid)
sleep 5
for f in spin mutex rwlock rwsem; do
	python3 run_nano.py --family $f --backend kd --layout ranges --post 0 --workers 32 --ms 2000 --warmup-ms 6000 >> $O/$T-warm.jsonl 2>&1
done
echo "smoke+warm $(date +%T) $(grep -c '"ok": true' $O/$T-smoke.jsonl $O/$T-warm.jsonl | tr '\n' ' ') bad $(grep -c '"ok": false' $O/$T-smoke.jsonl $O/$T-warm.jsonl | tr '\n' ' ')" >> $O/$T.txt
python3 run_grid.py --backends native kd tclock shfllock --profiles ${RG_SPIN:-spin_rg_p0 spin_rg_p512 spin_rg_p1536} \
	--workers $W --rounds 1 --ms 2000 --warmup-ms 500 --out $O/$T.jsonl > $O/$T.out 2>&1
echo "grid spin exit $?" >> $O/$T.txt
python3 run_grid.py --backends native kd tclock --profiles ${RG_OTHER:-mutex_rg_p0 mutex_rg_p512 mutex_rg_p1536 rwlock_rg_p0 rwlock_rg_p1536 rwsem_rg_p0 rwsem_rg_p1536} \
	--workers $W --rounds 1 --ms 2000 --warmup-ms 500 --out $O/$T.jsonl >> $O/$T.out 2>&1
echo "grid others exit $?" >> $O/$T.txt
kill -INT $(cat $O/kdd.pid)
for i in $(seq 90); do pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null || break; sleep 1; done
echo "RG_DONE $T $(date +%T) pcpu $(pc) complaints $(dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU') daemon left $(pgrep -fc '^/root/kdvenv/bin/python -u kd_daemon.py')" >> $O/$T.txt
