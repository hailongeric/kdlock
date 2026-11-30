#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# ncs3.sh TAG on kdnat24: the shape of Native and kd with longer non-critical
# sections, fixed and random (run_nano.py --post-rand: rounds uniform in
# [0, 2 * post]). Profiles: spin with two cache lines (array) and with a list
# of 8, the rcuht hash table (spin), mutex with two cache lines; two post
# values each, meant to put Native's peak near 8 and near 16 workers; 15
# worker counts across both nodes. Rebuilds and reloads the bench module
# (new struct kdb_run field post_rand). Lines in /root/ncs/TAG.jsonl.
T=${1:?tag}
S=/root/host_fs/kdlock; O=/root/ncs; mkdir -p $O
K=/mnt/kdlock-builds/kda/outnat3
pc() { python3 /root/pcpu.py obj_stock memcg_stock | tr '\n' ' '; }
echo "$T start $(uname -r) $(date +%T) pcpu $(pc)" >> $O/$T.txt
rmmod kd_bench 2>/dev/null
for m in tclock_rwsem_backend_km tclock_rwlock_backend_km tclock_mutex_backend_km tclock_backend_km; do rmmod $m 2>/dev/null; done
bash $S/bench/vm/tcbuild.sh $K > $O/$T-build.txt 2>&1 || { echo "build failed" >> $O/$T.txt; exit 1; }
for f in spin mutex rwlock rwsem; do insmod /root/tc/$f/*.ko || { echo "insmod $f failed" >> $O/$T.txt; exit 1; }; done
insmod /root/kdbt/bench/kd_bench.ko || { echo "insmod kd_bench failed" >> $O/$T.txt; exit 1; }
sync
(cd $S/jit || exit 1; setsid nohup /root/kdvenv/bin/python -u kd_daemon.py --state "" \
	--allow $S/bench/allow/kd_bench.txt -v > $O/$T-kdd.log 2>&1 < /dev/null & echo $! > $O/kdd.pid)
sleep 5
cd $S/bench
W="1 2 4 6 8 10 12 16 20 24 28 32 40 48 60"
for p in "spin array 2" "spin list 8" "spin ht 1" "mutex array 2"; do
	set -- $p
	python3 run_nano.py --family $1 --backend kd --layout $2 --lines $3 --post 2000 --workers 32 --ms 2000 --warmup-ms 6000 >> $O/$T-warm.jsonl 2>&1
done
for p in "spin array 2 1150 2300" "spin list 8 3800 7600" "spin ht 1 1900 3800" "mutex array 2 1700 3400"; do
	set -- $p
	for post in $4 $5; do
		for rnd in "" "--post-rand"; do
			for b in native kd; do
				python3 run_nano.py --family $1 --backend $b --layout $2 --lines $3 --post $post $rnd \
					--workers $W --ms 1000 --warmup-ms 300 | python3 -c "import json, sys
for l in sys.stdin:
    d = json.loads(l); d['profile'] = '$1_$2_$3'; print(json.dumps(d))" >> $O/$T.jsonl
			done
		done
	done
done
kill -INT $(cat $O/kdd.pid)
for i in $(seq 90); do pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null || break; sleep 1; done
echo "NCS3_DONE $T $(date +%T) pcpu $(pc) complaints $(dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU') daemon left $(pgrep -fc '^/root/kdvenv/bin/python -u kd_daemon.py')" >> $O/$T.txt
