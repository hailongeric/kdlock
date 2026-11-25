#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# rehot_ab.sh TAG: on kdall42, in one boot, the quick re-entry of a lock
# that delegated a moment ago (kd_deleg_rehot 10 ms) against none (0), for
# the delegated cases whose spinlock or mutex has a mode: SQLite readers
# (file-lock list), will-it-scale lock1 (files->file_lock), the shared UDP
# socket, futex wait and mutex (hash bucket), FxMark MWRM (rename mutex)
# and MWUM (unlink in a shared directory; rwsem, no mode: a control). One
# daemon (allow lists api torture mm lkp paper grid net, fresh state),
# three learning passes (plus MWUM at 60 four times), then two rounds in
# alternating order at 16 32 48 60 workers, 8-10 s per point. The full
# kdlock_stats difference per point; per-CPU lock bytes before and after.
T=${1:?tag}
S=/root/host_fs/kdlock/bench; A=/root/appbench; O=/root/rh; mkdir -p $O
ST=/sys/kernel/debug/kdlock_stats; P=/sys/module/kernel/parameters; TM=/root/rhtmp
snap() { grep -v "^#" $ST > $1; }
diffst() { paste $1 $2 | awk '{d=$4-$2; if (d) printf "%s %d ", $1, d}'; }
pc() { python3 /root/pcpu.py obj_stock memcg_stock | tr '\n' ' '; }
cx() { dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU|Out of memory'; }
ulimit -n 65536; ulimit -c 0
mkdir -p $TM; mountpoint -q $TM || mount -t tmpfs -o size=2G tmpfs $TM
mountpoint -q /tmp || mount -t tmpfs -o size=4G tmpfs /tmp
for b in udp_shared futex_shared; do gcc -O2 -Wall -pthread -o $A/$b $S/$b.c || exit 1; done
sq_prep() {
	rm -f $TM/sq.db*
	python3 - $TM/sq.db <<'PY'
import sqlite3, sys
c = sqlite3.connect(sys.argv[1]); c.execute("pragma journal_mode=delete")
c.execute("create table t (id integer primary key, v text)")
c.executemany("insert into t values (?, ?)", ((i, "x" * 64) for i in range(100000)))
c.commit(); c.close()
PY
}
sq_run() {	# N SECONDS (servers.sh's reader)
	python3 - $TM/sq.db $1 $2 <<'PY'
import multiprocessing as mp, os, random, sqlite3, sys, time
mp.set_start_method("fork")
path, n, secs = sys.argv[1], int(sys.argv[2]), float(sys.argv[3])
def work(i, q, start, stop):
    os.sched_setaffinity(0, {i % os.cpu_count()})
    c = sqlite3.connect(path, isolation_level=None, check_same_thread=False)
    r = random.Random(i); k = 0
    while time.time() < start: pass
    while time.time() < stop:
        c.execute("select v from t where id = ?", (r.randrange(100000),)).fetchone(); k += 1
    q.put(k)
q = mp.Queue(); start = time.time() + 1.0; stop = start + secs
ps = [mp.Process(target=work, args=(i, q, start, stop)) for i in range(n)]
for p in ps: p.start()
tot = sum(q.get() for _ in ps)
for p in ps: p.join()
print("%.0f" % (tot / secs))
PY
}
FXM=/root/fxm3
fx_clean() { while mountpoint -q $FXM; do umount $FXM 2>/dev/null || { sleep 1; umount -l $FXM; }; done; }
fx1() {	# TYPE N SECONDS
	mkdir -p $FXM; fx_clean
	mount -t tmpfs -o mode=0777,size=4G,nr_inodes=1m tmpfs $FXM
	(cd $A/tclocks/fxmark && timeout 60 ./bin/fxmark --type $1 --ncore $2 --nbg 0 \
		--duration $3 --directio 0 --root $FXM 2>&1 | awk 'NF == 4 && $1 ~ /^[0-9]+$/ {print $4}' | tail -1)
	for i in $(seq 30); do pgrep -x fxmark > /dev/null || break; sleep 1; done
	fx_clean
}
run1() {	# CASE N SECONDS -> rate
	case $1 in
	sqlite) sq_run $2 $3;;
	lock1) (cd $A/tclocks/will-it-scale && timeout 120 setarch linux64 -R ./build/lock1_threads -t $2 -s $3 -n 32 2>&1 | grep "^average:" | cut -d: -f2);;
	udp) timeout 120 $A/udp_shared -t $2 -s $3 -b 16 2>&1 | sed -n 's/^average://p';;
	futexw) timeout 120 $A/futex_shared -t $2 -s $3 -m wait 2>&1 | sed -n 's/^average://p';;
	futexm) timeout 120 $A/futex_shared -t $2 -s $3 -m mutex 2>&1 | sed -n 's/^average://p';;
	mwrm) fx1 MWRM $2 $3;;
	mwum) fx1 MWUM $2 $3;;
	esac
}
CASES=${RH_CASES:-"sqlite lock1 udp futexw futexm mwrm mwum"}
pass() {	# LABEL "WORKERS" SECONDS
	local c n r
	for c in $CASES; do
		[ $c = sqlite ] && sq_prep
		for n in $2; do
			snap $O/s0
			r=$(run1 $c $n $3)
			snap $O/s1
			echo "$T $1 $c $n ${r:-0} | $(diffst $O/s0 $O/s1)" >> $O/$T.txt
		done
	done
}
echo "$T start $(uname -r) $(date +%T) rehot $(cat $P/kd_deleg_rehot) pcpu $(pc) complaints $(cx)" >> $O/$T.txt
for a in api torture mm lkp paper grid net; do cat $S/allow/$a.txt; done > /root/allow_rh.txt
rm -f /root/kds_rh.json
(cd /root/host_fs/kdlock/jit || exit 1; setsid nohup /root/kdvenv/bin/python -u kd_daemon.py --state /root/kds_rh.json \
	--allow /root/allow_rh.txt -v > $O/$T-kdd.log 2>&1 < /dev/null & echo $! > $O/kdd.pid)
sleep 5
for i in 1 2 3; do pass learn$i "32 60" 6; done
for i in 1 2 3 4; do snap $O/s0; r=$(fx1 MWUM 60 8); snap $O/s1; echo "$T learn-mwum mwum 60 ${r:-0} | $(diffst $O/s0 $O/s1)" >> $O/$T.txt; done
echo "$T learned $(date +%T) pcpu $(pc)" >> $O/$T.txt
for r in 1 2; do
	[ $r = 1 ] && CFGS="10 0" || CFGS="0 10"
	for c in $CFGS; do
		echo $c > $P/kd_deleg_rehot
		pass rehot$c-r$r "16 32 48 60" ${RH_S:-10}
	done
done
echo 10 > $P/kd_deleg_rehot
kill -INT $(cat $O/kdd.pid)
for i in $(seq 90); do pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null || break; sleep 1; done
echo "RH_DONE $T $(date +%T) pcpu $(pc) daemon left $(pgrep -fc '^/root/kdvenv/bin/python -u kd_daemon.py') complaints $(cx)" >> $O/$T.txt
