#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# nano_pmu.sh TAG: why kd is ahead of TCLock (and Native) in the nano list
# and rcuht profiles, by hardware counters. On the native twin (kdnat22)
# with the modules of nano_list.sh (Native, kd, original TCLock). Every
# point runs 4 s; `perf stat -a` counts 2 s inside it: cycles, instructions
# and retired loads served by another core of the same socket
# (xsnp_fwd/no_fwd) or by the other socket (remote_hitm/fwd) or by memory;
# divided by the operations in those 2 s. Then `perf record -a` cycles at
# 60 workers for the list profiles: where the CPUs' time goes (holder's
# body, handover code, waiting). Output in /root/why.
T=${1:?tag}
S=/root/host_fs/kdlock; O=/root/why; mkdir -p $O/prof
cd $S/bench
rmmod kd_bench 2>/dev/null
for m in tclock_rwsem_backend_km tclock_rwlock_backend_km tclock_mutex_backend_km tclock_backend_km; do rmmod $m 2>/dev/null; done
for f in spin/tclock_backend_km mutex/tclock_mutex_backend_km rwlock/tclock_rwlock_backend_km rwsem/tclock_rwsem_backend_km; do
	insmod /root/tc/$f.ko || { echo "insmod $f failed" >> $O/$T.txt; exit 1; }
done
insmod /root/kdbt/bench/kd_bench.ko || { echo "insmod kd_bench failed" >> $O/$T.txt; exit 1; }
(cd $S/jit || exit 1; setsid nohup /root/kdvenv/bin/python -u kd_daemon.py --state "" \
	--allow $S/bench/allow/kd_bench.txt -v > $O/$T-kdd.log 2>&1 < /dev/null & echo $! > $O/kdd.pid)
sleep 5
for f in spin mutex rwlock; do
	python3 run_nano.py --family $f --backend kd --layout list --lines 8 --workers 32 --ms 2000 --warmup-ms 8000 >> $O/$T-warm.jsonl 2>&1
done
for f in spin mutex; do
	python3 run_nano.py --family $f --backend kd --layout ht --workers 32 --post 0 --ms 2000 --warmup-ms 8000 >> $O/$T-warm.jsonl 2>&1
done
EV=cycles,instructions,mem_load_l3_hit_retired.xsnp_fwd,mem_load_l3_hit_retired.xsnp_no_fwd,mem_load_l3_miss_retired.remote_hitm,mem_load_l3_miss_retired.remote_fwd,mem_load_l3_miss_retired.local_dram,mem_load_l3_miss_retired.remote_dram
point() {	# PROFILE FAMILY LINES WPCT POST LAYOUT N BACKEND [record]
	python3 run_nano.py --family $2 --backend $8 --layout $6 --lines $3 --write-pct $4 --post $5 \
		--workers $7 --ms 4000 --warmup-ms 1000 > $O/cur.json 2> $O/cur.err & p=$!
	sleep 2.2
	if [ "$9" = record ]; then
		perf record -a -e cycles -F 1999 -o $O/cur.data -- sleep 2 > /dev/null 2>&1
	else
		perf stat -a -x, -e $EV -o $O/cur.stat -- sleep 2
	fi
	wait $p
	if [ "$9" = record ]; then
		perf report -i $O/cur.data --sort sym --stdio 2>/dev/null | grep -E "^ +[0-9]" | head -30 > $O/prof/$T-$1-$7-$8.txt
		tail -1 $O/cur.json | python3 -c "import json,sys; r=json.loads(sys.stdin.read()); print('mops', r['mops'])" >> $O/prof/$T-$1-$7-$8.txt
		return
	fi
	python3 - $O/cur.json $O/cur.stat $1 >> $O/$T.jsonl <<'PY'
import json, sys
r = json.loads(open(sys.argv[1]).read().strip().splitlines()[-1])
ev = {}
for l in open(sys.argv[2]):
    f = l.strip().split(",")
    if len(f) > 3 and f[0] and f[0][0].isdigit():
        ev[f[2]] = float(f[0])
d = r.get("kd_delta", {})
print(json.dumps({"profile": sys.argv[3], "workers": r["workers"], "backend": r["backend"], "ok": r["ok"],
    "mops": r["mops"], "ev": ev, "delegated": d.get("delegated", 0), "handback": d.get("handback", 0),
    "sessions": d.get("sessions", 0), "writes": r.get("writes", 0)}))
PY
}
for N in ${PN_WORKERS:-8 32 60}; do
	for b in native kd tclock; do
		point spin_l02 spin 2 100 64 list $N $b
		point spin_l08 spin 8 100 64 list $N $b
		point mutex_l08 mutex 8 100 256 list $N $b
		point rwlock_l08_w100 rwlock 8 100 256 list $N $b
		point spin_ht_w100 spin 1 100 0 ht $N $b
		point mutex_ht_w100 mutex 1 100 0 ht $N $b
	done
done
for b in native kd tclock; do
	point spin_l08 spin 8 100 64 list 60 $b record
	point mutex_l08 mutex 8 100 256 list 60 $b record
	point mutex_ht_w100 mutex 1 100 0 ht 32 $b record
done
kill -INT $(cat $O/kdd.pid)
for i in $(seq 90); do pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null || break; sleep 1; done
echo "PMU_DONE $T $(date +%T) complaints $(dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU') daemon left $(pgrep -fc '^/root/kdvenv/bin/python -u kd_daemon.py')" >> $O/$T.txt
