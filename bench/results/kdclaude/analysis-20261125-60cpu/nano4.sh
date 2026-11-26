#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# nano4.sh TAG: the spinlock nano profiles (lists of 2, 4, 8 nodes; rcuht)
# with four backends alternating at every point: Native, kd, the original
# TCLock and ShflLock's spinlock (AQS, from the same tclock_backend tree),
# at 1 4 8 16 32 48 60 workers, 2 s per run after 1 s warm-up, one round.
# On kdtc1 after tc_ab.sh (the TCLock spin module stays loaded there); the
# daemon delegates the bench module only.
T=${1:?tag}
S=/root/host_fs/kdlock; O=/root/nano; mkdir -p $O
echo "$T start $(uname -r) $(date +%T)" >> $O/$T.txt
rmmod kd_bench 2>/dev/null
for f in spin/tclock_backend_km mutex/tclock_mutex_backend_km rwlock/tclock_rwlock_backend_km rwsem/tclock_rwsem_backend_km; do
	lsmod | grep -q "^$(basename $f) " || insmod /root/tc/$f.ko || { echo "insmod $f failed" >> $O/$T.txt; exit 1; }
done
insmod /root/kdbt/bench/kd_bench.ko || { echo "insmod kd_bench failed" >> $O/$T.txt; exit 1; }
sync
(cd $S/jit || exit 1; setsid nohup /root/kdvenv/bin/python -u kd_daemon.py --state "" \
	--allow $S/bench/allow/kd_bench.txt -v > $O/$T-kdd.log 2>&1 < /dev/null & echo $! > $O/kdd.pid)
sleep 5
cd $S/bench
python3 run_nano.py --family spin --backend kd --layout list --lines 8 --workers 32 --ms 2000 --warmup-ms 8000 >> $O/$T-warm.jsonl 2>&1
python3 run_nano.py --family spin --backend kd --layout ht --workers 32 --post 0 --ms 2000 --warmup-ms 8000 >> $O/$T-warm.jsonl 2>&1
python3 run_grid.py --backends native kd tclock shfllock --profiles spin_l02 spin_l04 spin_l08 spin_ht_w100 \
	--workers ${N4_WORKERS:-1 4 8 16 32 48 60} --rounds 1 --ms 2000 --warmup-ms 1000 --out $O/$T.jsonl > $O/$T.out 2>&1
echo "grid exit $?" >> $O/$T.txt
kill -INT $(cat $O/kdd.pid)
for i in $(seq 90); do pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null || break; sleep 1; done
echo "N4_DONE $(date +%T) complaints $(dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU') daemon left $(pgrep -fc '^/root/kdvenv/bin/python -u kd_daemon.py')" >> $O/$T.txt
