#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# nano_rehot.sh TAG: on kdnat23 (native twin of kdall42), the nano profiles
# where TCLock led at 8 workers (spin lists of 4 and 8 nodes) and two more,
# kd with kd_deleg_rehot 10 and 0 alternating at every point, plus Native
# and TCLock once, at 4 6 8 12 16 32 60 workers, 2 s per run after 1 s
# warm-up (as nl2). Setup as nano_list.sh (TCLock modules and the bench from
# tcbuild.sh; the daemon delegates the bench module only).
T=${1:?tag}
K=${K:-/mnt/kdlock-builds/kda/outnat3}
S=/root/host_fs/kdlock; O=/root/nano; mkdir -p $O; P=/sys/module/kernel/parameters
echo "$T start $(uname -r) $(date +%T)" >> $O/$T.txt
bash $S/bench/vm/tcbuild.sh $K >> $O/$T-build.txt 2>&1 || { echo "build failed" >> $O/$T.txt; exit 1; }
rmmod kd_bench 2>/dev/null
for m in tclock_rwsem_backend_km tclock_rwlock_backend_km tclock_mutex_backend_km tclock_backend_km; do rmmod $m 2>/dev/null; done
for f in spin/tclock_backend_km mutex/tclock_mutex_backend_km rwlock/tclock_rwlock_backend_km rwsem/tclock_rwsem_backend_km; do
	insmod /root/tc/$f.ko || { echo "insmod $f failed" >> $O/$T.txt; exit 1; }
done
insmod /root/kdbt/bench/kd_bench.ko || { echo "insmod kd_bench failed" >> $O/$T.txt; exit 1; }
sync
(cd $S/jit || exit 1; setsid nohup /root/kdvenv/bin/python -u kd_daemon.py --state "" \
	--allow $S/bench/allow/kd_bench.txt -v > $O/$T-kdd.log 2>&1 < /dev/null & echo $! > $O/kdd.pid)
sleep 5
cd $S/bench
for f in spin mutex; do
	python3 run_nano.py --family $f --backend kd --layout list --lines 8 --workers 32 --ms 2000 --warmup-ms 8000 >> $O/$T-warm.jsonl 2>&1
done
python3 run_nano.py --family spin --backend kd --layout ht --workers 32 --post 0 --ms 2000 --warmup-ms 8000 >> $O/$T-warm.jsonl 2>&1
one() {	# OUT BACKEND PROFILE N
	local a
	case $3 in
	spin_l04) a="--family spin --layout list --lines 4 --post 64";;
	spin_l08) a="--family spin --layout list --lines 8 --post 64";;
	mutex_l08) a="--family mutex --layout list --lines 8 --post 256";;
	spin_ht_w100) a="--family spin --layout ht --post 0";;
	esac
	python3 run_nano.py $a --backend $2 --workers $4 --ms 2000 --warmup-ms 1000 2>/dev/null | tail -1 |
		python3 -c "import json,sys; r=json.loads(sys.stdin.read()); r['profile']='$3'; r['cfg']='$1'; print(json.dumps(r))" >> $O/$T.jsonl
}
for n in 4 6 8 12 16 32 60; do
	for p in spin_l04 spin_l08 mutex_l08 spin_ht_w100; do
		one native native $p $n
		one tclock tclock $p $n
		echo 10 > $P/kd_deleg_rehot; one kd10 kd $p $n
		echo 0 > $P/kd_deleg_rehot; one kd0 kd $p $n
		echo 0 > $P/kd_deleg_rehot; one kd0b kd $p $n
		echo 10 > $P/kd_deleg_rehot; one kd10b kd $p $n
	done
done
echo 10 > $P/kd_deleg_rehot
kill -INT $(cat $O/kdd.pid)
for i in $(seq 90); do pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null || break; sleep 1; done
echo "NR_DONE $T $(date +%T) complaints $(dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU') daemon left $(pgrep -fc '^/root/kdvenv/bin/python -u kd_daemon.py')" >> $O/$T.txt
