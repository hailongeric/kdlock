#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# nano_list.sh TAG: the linked-list profiles (run_grid.py --profiles list,
# 2/4/8 nodes since nl2) and TCLock's rcuht hash table (--profiles ht)
# on the native twin built from the current source (CONFIG_KDLOCK_ALL off:
# the native locks are Linux's), Native, kd and the original TCLock
# alternating at every point, 1-60 workers (worker i on CPU i: up to 32 on
# node 0, then node 1). TCLock modules and the bench with its backend from
# bench/vm/tcbuild.sh; the daemon delegates the bench module only.
T=${1:?tag}
K=${K:-/mnt/kdlock-builds/kda/outnat3}
S=/root/host_fs/kdlock
O=/root/nano; mkdir -p $O
W="${NL_WORKERS:-1 2 4 8 12 16 24 32 40 48 56 60}"
echo "$T start $(uname -r) $(date +%T)" >> $O/$T.txt
bash $S/bench/vm/tcbuild.sh $K >> $O/$T-build.txt 2>&1 || { echo "build failed" >> $O/$T.txt; exit 1; }
rmmod kd_bench 2>/dev/null
for m in tclock_rwsem_backend_km tclock_rwlock_backend_km tclock_mutex_backend_km tclock_backend_km; do
	rmmod $m 2>/dev/null
done
for f in spin/tclock_backend_km mutex/tclock_mutex_backend_km rwlock/tclock_rwlock_backend_km rwsem/tclock_rwsem_backend_km; do
	insmod /root/tc/$f.ko || { echo "insmod $f failed" >> $O/$T.txt; exit 1; }
done
insmod /root/kdbt/bench/kd_bench.ko || { echo "insmod kd_bench failed" >> $O/$T.txt; exit 1; }
sync
(cd $S/jit || exit 1; setsid nohup /root/kdvenv/bin/python -u kd_daemon.py --state "" \
	--allow $S/bench/allow/kd_bench.txt -v > $O/$T-kdd.log 2>&1 < /dev/null & echo $! > $O/kdd.pid)
sleep 5
cd $S/bench
# Let the daemon publish the four families' images first (list and ht).
for f in spin mutex rwlock rwsem; do
	python3 run_nano.py --family $f --backend kd --layout list --lines 8 --workers 32 \
		--ms 2000 --warmup-ms 8000 >> $O/$T-warm.jsonl 2>&1
	python3 run_nano.py --family $f --backend kd --layout ht --workers 32 --post 0 \
		--ms 2000 --warmup-ms 8000 >> $O/$T-warm.jsonl 2>&1
done
python3 run_grid.py --backends native kd tclock --profiles ${NL_PROFILES:-list ht} --workers $W --rounds ${NL_ROUNDS:-1} \
	--ms 2000 --warmup-ms 1000 --out $O/$T.jsonl > $O/$T.out 2>&1
echo "grid exit $?" >> $O/$T.txt
kill -INT $(cat $O/kdd.pid)
for i in $(seq 90); do pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null || break; sleep 1; done
echo "NL_DONE $(date +%T) complaints $(dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU') daemon left $(pgrep -fc '^/root/kdvenv/bin/python -u kd_daemon.py')" >> $O/$T.txt
