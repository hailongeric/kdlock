#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# newapps.sh MODE TAG: screening of further applications for kernel-lock
# contention at 8 16 32 48 60 workers (one run per point, 10 s):
#   pgconn   PostgreSQL 17 (tmpfs, scale 100), pgbench -C -S: a new
#            connection, hence a new backend process, for every transaction
#   mdbconn  MariaDB 11.8 (as servers.sh), sysbench oltp_point_select with
#            --reconnect=1: a new connection for every transaction
#   fx       FxMark types in NA_FX on tmpfs (MWCM MWUM DWOM MRPM MRPH)
# MODE native: perf call graphs at 60 workers; off/on (kdall): a ksample
# profile at 60 (perf perturbs delegated mm sections). The full kdlock_stats
# difference over every point. Lines in /root/newapps/runs.txt.
MODE=${1:?mode}; TAG=${2:?tag}
O=/root/newapps; mkdir -p $O/prof
W=${NA_WORKERS:-"8 16 32 48 60"}; PN=${NA_PROF:-60}; D=${NA_S:-10}
APPS=${NA_APPS:-"pgconn mdbconn fx"}; FXT=${NA_FX:-"MWCM MWUM DWOM MRPM MRPH"}
S=/root/host_fs/kdlock/bench; ST=/sys/kernel/debug/kdlock_stats
SYMS=native_queued_spin_lock_slowpath,osq_lock,rwsem_down_write_slowpath,rwsem_down_read_slowpath,__mutex_lock.constprop.0,rwsem_optimistic_spin,mutex_spin_on_owner,rwsem_spin_on_owner,queued_write_lock_slowpath,queued_read_lock_slowpath
gcc -O2 -Wall -o /root/ksample $S/vm/ksample.c 2>/dev/null
snap() { [ -r $ST ] && grep -v "^#" $ST > $1 || : > $1; }
diffst() { paste $1 $2 | awk '{d=$4-$2; if (d) printf "%s %d ", $1, d}'; }
# point NAME N CMD...: CMD prints the rate on its last line
point() {
	local name=$1 n=$2 f=$O/prof/$TAG-$MODE-$1-$2; shift 2
	snap $O/s0
	( "$@" > $O/cur.out 2>&1 ) & local p=$!
	if [ $n = $PN ]; then
		sleep 4
		if [ $MODE = native ]; then
			perf record -a -g -F 499 -o $O/p.data -- sleep 4 > /dev/null 2>&1
			perf report -i $O/p.data --no-children --sort sym --stdio -g none 2>/dev/null | grep -E "^ +[0-9]" | head -30 > $f.txt
			perf report -i $O/p.data --no-children --sort sym --stdio -g caller,3,callee,function,percent \
				--max-stack 10 -S $SYMS 2>/dev/null | grep -v "^#" | grep . | head -120 > $f.callers.txt
		else
			/root/ksample -d 4 > $f.samples
			python3 $S/vm/ksample_report.py $f.samples --top 30 > $f.txt 2>&1
		fi
	fi
	wait $p
	snap $O/s1
	echo "$TAG $MODE $name $n $(tail -1 $O/cur.out) | $(diffst $O/s0 $O/s1)" >> $O/runs.txt
}

# ---- PostgreSQL, a connection per transaction --------------------------------
PG=/opt/lkp-pgsql/bin; PGD=/var/tmp/lkppg
pg_up() {
	[ -x $PG/postgres ] || return 1
	id lkppg > /dev/null 2>&1 || return 1
	mkdir -p $PGD; mountpoint -q $PGD || mount -t tmpfs -o size=8G tmpfs $PGD
	chown lkppg $PGD; rm -rf $PGD/data
	su lkppg -c "$PG/initdb -D $PGD/data" > $O/pg-init.log 2>&1 || return 1
	su lkppg -c "$PG/pg_ctl -D $PGD/data -l $PGD/log -w -o '-c shared_buffers=4GB -c max_connections=300 -c fsync=off -c synchronous_commit=off -c max_wal_size=8GB' start" >> $O/pg-init.log 2>&1 || return 1
	su lkppg -c "$PG/createdb bench && $PG/pgbench -q -i -s 100 bench" >> $O/pg-init.log 2>&1
}
pg_down() { su lkppg -c "$PG/pg_ctl -D $PGD/data -m fast -w stop" > /dev/null 2>&1; cd /; umount $PGD; }
pgc() { su lkppg -c "$PG/pgbench -C -S -c $1 -j $1 -T $D bench" 2>&1 | sed -n 's/^tps = \([0-9.]*\).*/\1/p' | head -1; }

# ---- MariaDB, a connection per transaction -----------------------------------
MD=/var/lib/mariadb/bench SOCK=/run/mysqld/bench.sock
DB="--mysql-socket=$SOCK --mysql-user=root --mysql-db=sbtest --tables=8 --table-size=100000"
mdb_up() {
	mkdir -p $MD /run/mysqld; mountpoint -q $MD && umount $MD; mount -t tmpfs -o size=8G tmpfs $MD
	chown mysql:mysql $MD /run/mysqld
	runuser -u mysql -- mariadb-install-db --datadir=$MD --auth-root-authentication-method=normal > $O/mdb-install.log 2>&1 || return 1
	runuser -u mysql -- mariadbd --datadir=$MD --socket=$SOCK --skip-networking --skip-log-bin \
		--innodb-buffer-pool-size=4G --innodb-log-file-size=1G --innodb-flush-log-at-trx-commit=0 \
		--max-connections=1024 --performance-schema=OFF --pid-file=/run/mysqld/bench.pid > $O/mdb.log 2>&1 &
	for i in $(seq 60); do [ -S $SOCK ] && mariadb -S $SOCK -uroot -e "select 1" > /dev/null 2>&1 && break; sleep 1; done
	mariadb -S $SOCK -uroot -e "create database sbtest" || return 1
	sysbench oltp_read_write $DB --threads=8 prepare > $O/sb-prepare.log 2>&1
}
mdb_down() {
	[ -f /run/mysqld/bench.pid ] && kill $(cat /run/mysqld/bench.pid)
	for i in $(seq 300); do pgrep -x mariadbd > /dev/null || break; sleep 1; done
	pkill -9 -x mariadbd; while pgrep -x mariadbd > /dev/null; do sleep 1; done
	umount $MD 2>/dev/null
}
mdbc() {
	sysbench oltp_point_select $DB --reconnect=1 --threads=$1 --time=$D --report-interval=0 run 2>&1 | \
		sed -n 's/.*transactions: *[0-9]* *(\([0-9.]*\) per sec.)/\1/p' | head -1
}

# ---- FxMark on tmpfs ---------------------------------------------------------------
FXM=/root/fxm
fx1() {	# TYPE N
	mkdir -p $FXM; mount -t tmpfs -o mode=0777,size=16G tmpfs $FXM
	(cd /root/appbench/tclocks/fxmark && timeout 120 ./bin/fxmark --type $1 --ncore $2 --nbg 0 \
		--duration $D --directio 0 --root $FXM 2>&1 | awk 'NF == 4 && $1 ~ /^[0-9]+$/ {print $4}' | tail -1)
	umount $FXM
}

for a in $APPS; do
	case $a in
	pgconn)
		pg_up || { echo "$TAG $MODE pgconn setup failed" >> $O/runs.txt; pg_down; continue; }
		for n in $W; do point pgconn $n pgc $n; done
		pg_down;;
	mdbconn)
		mdb_up || { echo "$TAG $MODE mdbconn setup failed" >> $O/runs.txt; mdb_down; continue; }
		for n in $W; do point mdbconn $n mdbc $n; done
		mdb_down;;
	fx)
		for t in $FXT; do for n in $W; do point fx-$t $n fx1 $t $n; done; done;;
	esac
done
echo "NA_DONE $TAG $MODE $(date +%T) complaints $(dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU')" >> $O/runs.txt
