#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# servers.sh MODE TAG: real servers installed with apt in the guest (the
# user, 2026-11-25; their autostart is disabled, each is started here by
# hand): MariaDB 11.8 driven by sysbench OLTP (point_select, read_write),
# nginx 1.28 serving a 64 KiB file (wrk), and SQLite 3.46 read by N
# processes (Python's sqlite3). N = connections / worker processes. Value:
# per second, higher is better. MODE as realapps.sh; KSAMPLE=N profiles
# that point with ksample. Lines in /root/real/runs.txt.
MODE=${1:?mode}; TAG=${2:?tag}
O=/root/real; mkdir -p $O/prof
W=${SV_WORKERS:-"1 8 16 32 48 60"}
APPS=${SV_APPS:-"mariadb nginx sqlite"}
S=/root/host_fs/kdlock/bench; T=/root/svtmp
st() { [ -r /sys/kernel/debug/kdlock_stats ] && awk '$1~/^(delegated|handback|hb_frontier|hb_user|hb_miss|sessions)$/{printf "%s %s ", $1, $2}' /sys/kernel/debug/kdlock_stats; }
mkdir -p $T; mountpoint -q $T || mount -t tmpfs -o size=16G tmpfs $T
gcc -O2 -Wall -o /root/ksample $S/vm/ksample.c 2>/dev/null

# ---- MariaDB ------------------------------------------------------------------
# The package's AppArmor profile lets mariadbd write under /var/lib/mariadb
# and /run/mysqld only: the data directory is a tmpfs mounted there.
MD=/var/lib/mariadb/bench SOCK=/run/mysqld/bench.sock
DB="--mysql-socket=$SOCK --mysql-user=root --mysql-db=sbtest --tables=8 --table-size=100000"
mdb_up() {
	mkdir -p $MD /run/mysqld; mountpoint -q $MD && umount $MD; mount -t tmpfs -o size=8G tmpfs $MD
	# Started as the mysql user, as the packaged unit does: the profile
	# grants neither dac_override nor setuid/setgid to a root mariadbd.
	chown mysql:mysql $MD /run/mysqld
	runuser -u mysql -- mariadb-install-db --datadir=$MD --auth-root-authentication-method=normal > $O/mdb-install.log 2>&1 || return 1
	runuser -u mysql -- mariadbd --datadir=$MD --socket=$SOCK --skip-networking --skip-log-bin \
		--innodb-buffer-pool-size=4G --innodb-log-file-size=1G --innodb-flush-log-at-trx-commit=0 \
		--max-connections=1024 --performance-schema=OFF --pid-file=/run/mysqld/bench.pid > $O/mdb.log 2>&1 &
	for i in $(seq 60); do [ -S $SOCK ] && mariadb -S $SOCK -uroot -e "select 1" > /dev/null 2>&1 && break; sleep 1; done
	mariadb -S $SOCK -uroot -e "create database sbtest" || return 1
	sysbench oltp_read_write $DB --threads=8 prepare > $O/sb-prepare.log 2>&1
}
mdb_down() {	# until it is gone: a slow shutdown ran into the next application (s1)
	[ -f /run/mysqld/bench.pid ] && kill $(cat /run/mysqld/bench.pid)
	for i in $(seq 300); do pgrep -x mariadbd > /dev/null || break; sleep 1; done
	pkill -9 -x mariadbd; while pgrep -x mariadbd > /dev/null; do sleep 1; done
	umount $MD 2>/dev/null
}
mdb_run() {	# TEST N
	sysbench $1 $DB --threads=$2 --time=${SV_S:-10} --report-interval=0 run 2>&1 | \
		sed -n 's/.*transactions: *[0-9]* *(\([0-9.]*\) per sec.)/\1/p' | head -1
}

# ---- nginx ---------------------------------------------------------------------
ngx_conf() {	# N
	mkdir -p $T/ngx/html $T/ngx/logs
	head -c 65536 /dev/urandom > $T/ngx/html/p64k
	cat > $T/ngx/nginx.conf <<NGX
worker_processes $1;
pid $T/ngx/nginx.pid;
error_log $T/ngx/logs/error.log;
events { worker_connections 4096; accept_mutex off; }
http {
	access_log off; sendfile on; open_file_cache off; keepalive_requests 100000;
	server { listen 127.0.0.1:8081 reuseport; root $T/ngx/html; }
}
NGX
}
ngx_run() {	# N
	ngx_conf $1
	nginx -c $T/ngx/nginx.conf -p $T/ngx || return
	sleep 1
	/root/appbench/wrk/wrk -t64 -c100 -d${SV_S:-10}s http://127.0.0.1:8081/p64k 2>&1 | sed -n 's/^Requests\/sec: *//p'
	nginx -c $T/ngx/nginx.conf -p $T/ngx -s quit; sleep 1
	pkill -x nginx; sleep 1
}

# ---- SQLite ------------------------------------------------------------------
sq_prep() {
	rm -f $T/sq.db*
	python3 - $T/sq.db <<'PY'
import sqlite3, sys
c = sqlite3.connect(sys.argv[1]); c.execute("pragma journal_mode=delete")
c.execute("create table t (id integer primary key, v text)")
c.executemany("insert into t values (?, ?)", ((i, "x" * 64) for i in range(100000)))
c.commit(); c.close()
PY
}
sq_run() {	# N: point selects per second over N processes, each its own connection
	python3 - $T/sq.db $1 ${SV_S:-10} <<'PY'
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

run_point() {	# APP N
	case $1 in
	mariadb-ps) mdb_run oltp_point_select $2;;
	mariadb-rw) mdb_run oltp_read_write $2;;
	nginx) ngx_run $2;;
	sqlite) sq_run $2;;
	esac
}
for a in $APPS; do
	case $a in
	mariadb) mdb_up || { echo "$TAG $MODE mariadb setup failed" >> $O/runs.txt; mdb_down; continue; }; subs="mariadb-ps mariadb-rw";;
	sqlite) sq_prep; subs=sqlite;;
	*) subs=$a;;
	esac
	for sub in $subs; do
		for n in $W; do
			s0=$(st)
			if [ "${KSAMPLE:-0}" = $n ]; then
				( run_point $sub $n > $O/sv.$$ ) & p=$!
				sleep 5; /root/ksample -d 4 > $O/prof/$TAG-$MODE-$sub-$n.samples; wait $p
				r=$(cat $O/sv.$$)
			else
				r=$(run_point $sub $n)
			fi
			echo "$TAG $MODE $sub $n ${r:-0} per-s | $s0| $(st)" >> $O/runs.txt
		done
	done
	[ $a = mariadb ] && mdb_down
done
echo "SV_DONE $TAG $MODE $(date +%T)" >> $O/runs.txt
