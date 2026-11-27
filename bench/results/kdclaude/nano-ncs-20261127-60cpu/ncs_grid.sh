#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# ncs_grid.sh TAG: the nano profiles with a non-critical section
# (run_grid.py --profiles ncs; post values from ncs_cal.sh) on the native twin
# kdnat24, backends alternating at every point: Native, kd, the original
# TCLock, and ShflLock's spinlock for the spin profiles; 1 2 3 4 6 8 16 32 48
# 60 workers, 2 s per run after 0.5 s warm-up, one round. The daemon
# delegates the bench module only (fresh state, warm-up runs first).
# Needs the modules loaded by ncs_cal.sh (or loads them).
# NCS_SPIN, NCS_OTHER: other profile lists (g2: the two-cache-line profiles).
T=${1:?tag}
S=/root/host_fs/kdlock; O=/root/ncs; mkdir -p $O
K=/mnt/kdlock-builds/kda/outnat3
W=${NCS_WORKERS:-"1 2 3 4 6 8 16 32 48 60"}
pc() { python3 /root/pcpu.py obj_stock memcg_stock | tr '\n' ' '; }
echo "$T start $(uname -r) $(date +%T) pcpu $(pc)" >> $O/$T.txt
if ! [ -e /dev/kdbench ]; then
	[ -f /root/kdbt/bench/kd_bench.ko ] || bash $S/bench/vm/tcbuild.sh $K > $O/$T-build.txt 2>&1 || { echo "build failed" >> $O/$T.txt; exit 1; }
	for f in spin mutex rwlock rwsem; do insmod /root/tc/$f/*.ko 2>/dev/null; done
	insmod /root/kdbt/bench/kd_bench.ko || { echo "insmod kd_bench failed" >> $O/$T.txt; exit 1; }
fi
sync
(cd $S/jit || exit 1; setsid nohup /root/kdvenv/bin/python -u kd_daemon.py --state "" \
	--allow $S/bench/allow/kd_bench.txt -v > $O/$T-kdd.log 2>&1 < /dev/null & echo $! > $O/kdd.pid)
sleep 5
cd $S/bench
for f in spin mutex rwlock rwsem; do
	python3 run_nano.py --family $f --backend kd --layout list --lines 8 --post 1024 --workers 32 --ms 2000 --warmup-ms 6000 >> $O/$T-warm.jsonl 2>&1
done
for f in spin mutex; do
	python3 run_nano.py --family $f --backend kd --layout ht --post 768 --workers 32 --ms 2000 --warmup-ms 6000 >> $O/$T-warm.jsonl 2>&1
done
python3 run_grid.py --backends native kd tclock shfllock --profiles ${NCS_SPIN:-spin_l02_ncs spin_l04_ncs spin_l08_ncs spin_ht_ncs} \
	--workers $W --rounds 1 --ms 2000 --warmup-ms 500 --out $O/$T.jsonl > $O/$T.out 2>&1
echo "grid spin exit $?" >> $O/$T.txt
python3 run_grid.py --backends native kd tclock --profiles ${NCS_OTHER:-mutex_l02_ncs mutex_l08_ncs mutex_ht_ncs rwlock_l08_ncs rwsem_l08_ncs} \
	--workers $W --rounds 1 --ms 2000 --warmup-ms 500 --out $O/$T.jsonl >> $O/$T.out 2>&1
echo "grid others exit $?" >> $O/$T.txt
kill -INT $(cat $O/kdd.pid)
for i in $(seq 90); do pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null || break; sleep 1; done
echo "NCS_DONE $T $(date +%T) pcpu $(pc) complaints $(dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU') daemon left $(pgrep -fc '^/root/kdvenv/bin/python -u kd_daemon.py')" >> $O/$T.txt
