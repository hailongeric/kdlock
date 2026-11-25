#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# newapps2.sh MODE TAG: second screening (one run per point, 10 s), at
# 8 16 32 48 60 workers:
#   spawn  xargs -P N -n 4 sha256sum over small files of /usr: short-lived
#          processes of one binary (exec, the shared libraries' mappings)
#   rg     ripgrep 15 with N threads over /usr/share /usr/include /usr/lib:
#          threads of one process opening, reading and closing files
#   caddy  Caddy 2.6 (Go) with GOMAXPROCS=N serving a 1 KiB file, wrk with
#          keep-alive (caddy-ka) and with a new connection per request
#          (caddy-cl); one Go netpoller (epoll) for all connections
#   fx     FxMark MWCM MWUM DWOM MRPM on a tmpfs of at most 4 GiB and 1 M
#          inodes (newapps.sh's unbounded tmpfs ran the guest out of memory)
# MODE native/off: perf call graphs at 60; on: ksample at 60. Full
# kdlock_stats difference per point. Lines in /root/newapps/runs2.txt.
MODE=${1:?mode}; TAG=${2:?tag}
O=/root/newapps; mkdir -p $O/prof2
W=${NA_WORKERS:-"8 16 32 48 60"}; PN=${NA_PROF:-60}; D=${NA_S:-10}
APPS=${NA_APPS:-"spawn rg caddy fx"}; FXT=${NA_FX:-"MWCM MWUM DWOM MRPM"}
S=/root/host_fs/kdlock/bench; ST=/sys/kernel/debug/kdlock_stats; T=/root/na2tmp
SYMS=native_queued_spin_lock_slowpath,osq_lock,rwsem_down_write_slowpath,rwsem_down_read_slowpath,__mutex_lock.constprop.0,rwsem_optimistic_spin,mutex_spin_on_owner,rwsem_spin_on_owner,queued_write_lock_slowpath,queued_read_lock_slowpath,kd_q_lock_slow,kd_q_lock_plain,kd_wait_sleepable,kd_wait_spin,kd_rwsem_spin_for,kd_mutex_sleep,kd_rw_era_wait
gcc -O2 -Wall -o /root/ksample $S/vm/ksample.c 2>/dev/null
mkdir -p $T; mountpoint -q $T || mount -t tmpfs -o size=2G tmpfs $T
snap() { [ -r $ST ] && grep -v "^#" $ST > $1 || : > $1; }
diffst() { paste $1 $2 | awk '{d=$4-$2; if (d) printf "%s %d ", $1, d}'; }
point() {	# NAME N CMD...: CMD prints the rate on its last line
	local name=$1 n=$2 f=$O/prof2/$TAG-$MODE-$1-$2; shift 2
	snap $O/s0
	( "$@" > $O/cur2.out 2>&1 ) & local p=$!
	if [ $n = $PN ]; then
		sleep 4
		if [ $MODE = on ]; then
			/root/ksample -d 4 > $f.samples
			python3 $S/vm/ksample_report.py $f.samples --top 30 > $f.txt 2>&1
		else
			perf record -a -g -F 499 -o $O/p2.data -- sleep 4 > /dev/null 2>&1
			perf report -i $O/p2.data --no-children --sort sym --stdio -g none 2>/dev/null | grep -E "^ +[0-9]" | head -30 > $f.txt
			perf report -i $O/p2.data --no-children --sort sym --stdio -g caller,3,callee,function,percent \
				--max-stack 12 -S $SYMS 2>/dev/null | grep -v "^#" | grep . | head -150 > $f.callers.txt
			rm -f $O/p2.data
		fi
	fi
	wait $p
	snap $O/s1
	echo "$TAG $MODE $name $n $(tail -1 $O/cur2.out) | $(diffst $O/s0 $O/s1)" >> $O/runs2.txt
}

# ---- spawn: xargs sha256sum ------------------------------------------------------
spawn_prep() {
	find /usr/share /usr/include -type f -size -16k 2>/dev/null | head -200000 > $T/files1
	for i in $(seq 20); do cat $T/files1; done > $T/files
	xargs -a $T/files1 -P 32 -n 64 cat > /dev/null 2>&1	# page cache
}
spawn1() { timeout $D xargs -a $T/files -P $1 -n 4 sha256sum 2>/dev/null | wc -l | awk -v d=$D '{printf "%.0f\n", $1 / d}'; }

# ---- rg ------------------------------------------------------------------------
RGD="/usr/share /usr/include /usr/lib"
rg_prep() { rg -j 32 -c --no-messages zqxkdlockzq $RGD > /dev/null 2>&1; du -sb --apparent-size $RGD 2>/dev/null | awk '{s+=$1} END {print s}' > $T/rgbytes; }
rg1() {	# GB/s searched over D seconds of repeated searches
	local t0=$(date +%s.%N) k=0
	while :; do
		rg -j $1 -c --no-messages zqxkdlockzq $RGD > /dev/null 2>&1; k=$((k + 1))
		awk -v t0=$t0 -v t=$(date +%s.%N) -v d=$D 'BEGIN {exit !(t - t0 < d)}' || break
	done
	awk -v t0=$t0 -v t=$(date +%s.%N) -v k=$k -v b=$(cat $T/rgbytes) 'BEGIN {printf "%.3f\n", k * b / (t - t0) / 1e9}'
}

# ---- caddy -----------------------------------------------------------------------
caddy_up() {	# N
	mkdir -p $T/www; head -c 1024 /dev/urandom | base64 -w 0 | head -c 1024 > $T/www/p1k
	printf '{\n\tadmin off\n\tauto_https off\n}\n:8082 {\n\troot * %s/www\n\tfile_server\n}\n' $T > $T/Caddyfile
	GOMAXPROCS=$1 XDG_DATA_HOME=$T XDG_CONFIG_HOME=$T caddy run --config $T/Caddyfile --adapter caddyfile > $T/caddy.log 2>&1 &
	echo $! > $T/caddy.pid
	for i in $(seq 30); do curl -s -o /dev/null http://127.0.0.1:8082/p1k && return 0; sleep 0.5; done
	return 1
}
caddy_down() { kill $(cat $T/caddy.pid) 2>/dev/null; for i in $(seq 30); do pgrep -x caddy > /dev/null || return; sleep 0.5; done; pkill -9 -x caddy; }
caddy1() {	# N MODE(ka|cl)
	caddy_up $1 || { echo 0; caddy_down; return; }
	if [ $2 = cl ]; then
		/root/appbench/wrk/wrk -t8 -c128 -d${D}s -H "Connection: close" http://127.0.0.1:8082/p1k 2>&1 | sed -n 's/^Requests\/sec: *//p'
	else
		/root/appbench/wrk/wrk -t8 -c256 -d${D}s http://127.0.0.1:8082/p1k 2>&1 | sed -n 's/^Requests\/sec: *//p'
	fi
	caddy_down
}

# ---- FxMark, bounded tmpfs -----------------------------------------------------------
FXM=/root/fxm2
fx_clean() { while mountpoint -q $FXM; do umount $FXM 2>/dev/null || { sleep 1; umount -l $FXM; }; done; }
fx1() {	# TYPE N
	mkdir -p $FXM; fx_clean
	mount -t tmpfs -o mode=0777,size=4G,nr_inodes=1m tmpfs $FXM
	(cd /root/appbench/tclocks/fxmark && timeout 60 ./bin/fxmark --type $1 --ncore $2 --nbg 0 \
		--duration $D --directio 0 --root $FXM 2>&1 | awk 'NF == 4 && $1 ~ /^[0-9]+$/ {print $4}' | tail -1)
	for i in $(seq 30); do pgrep -x fxmark > /dev/null || break; sleep 1; done
	fx_clean
}

for a in $APPS; do
	case $a in
	spawn) spawn_prep; for n in $W; do point spawn $n spawn1 $n; done;;
	rg) rg_prep; for n in $W; do point rg $n rg1 $n; done;;
	caddy) for n in $W; do point caddy-ka $n caddy1 $n ka; done
	       for n in $W; do point caddy-cl $n caddy1 $n cl; done;;
	fx) for t in $FXT; do for n in $W; do point fx-$t $n fx1 $t $n; done; done;;
	esac
done
echo "NA2_DONE $TAG $MODE $(date +%T) complaints $(dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU|Out of memory')" >> $O/runs2.txt
