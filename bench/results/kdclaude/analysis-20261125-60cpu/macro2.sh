#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# macro2.sh MODE TAG: the application list of the user (2026-11-26) as macro
# candidates, at MW workers (default 8 16 32 48 60), one run per point, the
# full kdlock_stats difference per point, a perf call-graph profile at
# MP workers (default 60) unless MODE is on (perf perturbs delegated mm
# sections). Apps (M2_APPS):
#   fb-webserver fb-varmail fb-webproxy  filebench, N threads, tmpfs, 10 s
#   metis-wc metis-hist                  Metis (IntervalVM copy), -p N, seconds -> 1/s
#   exim       Exim 4.99 receiving only (queue_only), spool on tmpfs; N SMTP
#              clients with persistent connections send 1 KiB messages; msgs/s
#   afl        AFL++: N fuzzer instances (one main) on one small target; execs/s
#   phpfpm     PHP-FPM + OPcache, pm=static with N children behind nginx, one
#              warmed dynamic endpoint, wrk; req/s
#   mergerfs-attr0 mergerfs-default  N du processes over disjoint hot
#              directories of one mergerfs mount (cache.attr=0, then the
#              defaults); du runs/s
#   ngxcache-flat ngxcache-l12  nginx reverse proxy cache fill, N workers, distinct
#              cacheable GETs, use_temp_path=off, cache directory flat or
#              levels=1:2; req/s
#   gitco-flat gitco-tree  git checkout with checkout.workers=N into an empty
#              directory: one directory of many small files, then a whole
#              source tree; files/s
#   vips       libvips 8.18 (Ubuntu package): sharpen and resize of a 12000x12000
#              RGB image with N threads; runs/s
#   parsec-dedup parsec-vips  PARSEC 3.0 with its simlarge inputs (built with
#              GCC 11): dedup -c -p -v -t N, vips im_benchmark with
#              IM_CONCURRENCY=N; repeated for D seconds, runs/s; above 60
#              workers the threads stay on CPUs 0-59
#   smb-brl    Samba 4.23 (smbd started by hand on a tmpfs share, oplocks and
#              leases off): N CIFS mounts of it with their own connections
#              (own smbd each); worker i takes and releases its own 32-byte
#              range of one shared file (brl.c); lock/unlock pairs per second
#   smb-lockbench  smbtorture raw.bench-lock: N SMB1 connections pass locks
#              round a ring of N + 1 bytes of one file; locks/s
#   dbench-tmpfs dbench-ext4  dbench 4.0 (client.load), N clients, on tmpfs or
#              on ext4 on an 8 GiB RAM disk (fresh per point); MB/s
#   rsync-link N independent `rsync -a --omit-dir-times --link-dest=PREV`
#              jobs copy disjoint sets of small files into one fresh flat
#              directory; every file is in PREV, so each becomes a link()
#              into that directory; rounds until D seconds of rsync time;
#              files/s
#   tar-x      N `tar -x` of one small-file archive (Go's test tree, 3454
#              files in 319 directories) into N fresh directories of one
#              tmpfs (CI cache restore, container layer unpacking); rounds
#              until D seconds of tar time; files/s
#   ovl-chown  overlayfs copy-up: N `chown` (through xargs) of disjoint name
#              sets of one flat lower directory (60 x OK files of 512 bytes)
#              through a fresh overlay mount per round (a container build's
#              `chown -R`); upper, work and lower on tmpfs; files/s
#   logtail    N services append 100-byte lines to their own log files in one
#              directory (append.c) while one `tail -F` follows all of them
#              through inotify (log shipping); lines/s
#   ctr-runc ctr-crun  container start storm: N launchers (ctr_loop.py) each
#              start and stop containers one after the other with runc 1.4
#              or crun 1.21 (`runc spec` defaults: new pid, network, ipc,
#              uts, mount and cgroup namespaces, own cgroup, /proc /dev /sys
#              mounts), each on an overlay root over a shared busybox rootfs
#              (all on tmpfs); /bin/true as the process; containers/s
# Lines in /root/m2/runs.txt.
MODE=${1:?mode}; TAG=${2:?tag}
O=/root/m2; mkdir -p $O/prof $O/tmp
W=${MW:-"8 16 32 48 60"}; PN=${MP:-60}; D=${M2_S:-10}
APPS=${M2_APPS:-"fb-webserver fb-varmail fb-webproxy metis-wc metis-hist exim afl phpfpm mergerfs-attr0 mergerfs-default ngxcache-flat ngxcache-l12 gitco-flat gitco-tree vips"}
S=/root/host_fs/kdlock/bench; X=$S/results/kdclaude/analysis-20261125-60cpu; A=/root/appbench; B=/root/lkpbench
ST=/sys/kernel/debug/kdlock_stats
SYMS=native_queued_spin_lock_slowpath,osq_lock,rwsem_down_write_slowpath,rwsem_down_read_slowpath,__mutex_lock.constprop.0,rwsem_optimistic_spin,mutex_spin_on_owner,rwsem_spin_on_owner,queued_write_lock_slowpath,queued_read_lock_slowpath,kd_q_lock_slow,kd_q_lock_plain,kd_wait_sleepable,kd_wait_spin,kd_rwsem_spin_for,kd_mutex_sleep,kd_rw_era_wait
ulimit -n 65536; ulimit -c 0
snap() { [ -r $ST ] && grep -v "^#" $ST > $1 || : > $1; }
diffst() { paste $1 $2 | awk '{d=$4-$2; if (d) printf "%s %d ", $1, d}'; }
cx() { dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU|Out of memory|segfault'; }
point() {	# NAME N CMD...: CMD prints the rate on its last line
	local name=$1 n=$2 f=$O/prof/$TAG-$MODE-$1-$2 c0=$(cx); shift 2
	snap $O/s0
	( "$@" > $O/cur.out 2>&1 ) & local p=$!
	if [ $n = $PN ] && [ $MODE != on ] && [ "${M2_PROF:-1}" = 1 ]; then
		sleep ${M2_PROF_AT:-4}
		perf record -a -g -F 499 -o $O/p.data -- sleep 4 > /dev/null 2>&1
		perf report -i $O/p.data --no-children --sort sym --stdio -g none 2>/dev/null | grep -E "^ +[0-9]" | head -30 > $f.txt
		perf report -i $O/p.data --no-children --sort sym --stdio -g caller,2,callee,function,percent \
			--max-stack 12 -S $SYMS 2>/dev/null | grep -v "^#" | grep . | head -160 > $f.callers.txt
		rm -f $O/p.data
	fi
	wait $p
	snap $O/s1
	echo "$TAG $MODE $name $n $(tail -1 $O/cur.out) complaints $(( $(cx) - c0 )) | $(diffst $O/s0 $O/s1)" >> $O/runs.txt
}
tmpmount() {	# DIR SIZE [INODES]
	mkdir -p $1; while mountpoint -q $1; do umount $1 2>/dev/null || { sleep 1; umount -l $1; }; done
	mount -t tmpfs -o size=$2${3:+,nr_inodes=$3} tmpfs $1
}
tmpclean() { while mountpoint -q $1; do umount $1 2>/dev/null || { sleep 1; umount -l $1; }; done; }

# ---- filebench ------------------------------------------------------------------
fb1() {	# WORKLOAD N
	local d=$O/fbfs F=$B/filebench/inst
	tmpmount $d 8G 4m
	sed -e "s#^set \$dir=.*#set \$dir=$d#" -e "s#^set \$nthreads=.*#set \$nthreads=$2#" \
	    -e "s#^set \$nfiles=1000\$#set \$nfiles=${FB_NFILES:-20000}#" \
	    -e "s#^run .*#run $D#" $F/share/filebench/workloads/$1.f > $O/tmp/fb.f
	echo 0 > /proc/sys/kernel/randomize_va_space
	timeout $((D + 300)) $F/bin/filebench -f $O/tmp/fb.f 2>&1 | sed -n 's/.*IO Summary:.* \([0-9.]*\) ops\/s.*/\1/p' | tail -1
	echo 2 > /proc/sys/kernel/randomize_va_space
	cd /; tmpclean $d
}

# ---- Metis --------------------------------------------------------------------------
metis1() {	# APP N: runs per second (1 / wall time)
	local t0 t1
	cd $A/ivm/metis
	t0=$(date +%s.%N)
	timeout 600 taskset -c 0-$(($2 - 1)) ./obj/app/$1 ${METIS_ARGS[$1]} -p $2 > $O/tmp/metis.out 2>&1 || { echo 0; cd /; return; }
	t1=$(date +%s.%N)
	cd /; awk -v a=$t0 -v b=$t1 'BEGIN {printf "%.4f\n", 1 / (b - a)}'
}
declare -A METIS_ARGS
MI=/root/m2in
METIS_ARGS[wc]=$MI/wc.txt
METIS_ARGS[hist]=$MI/hist2g.bmp
metis_prep() {	# inputs, kept on disk (page cache): 512 MB of the Psearchy text, a 512 MB 24-bit BMP
	mkdir -p $MI
	[ -s $MI/wc.txt ] || find $A/text -type f -size +1k 2>/dev/null | while read f; do cat "$f"; done | head -c 536870912 > $MI/wc.txt
	[ -s $MI/hist2g.bmp ] || python3 - $MI/hist2g.bmp <<'PY'
import os, struct, sys
w, h = 16384, 43690
img = w * 3 * h
with open(sys.argv[1], "wb") as f:
    f.write(b"BM" + struct.pack("<IHHI", 54 + img, 0, 0, 54))
    f.write(struct.pack("<IiiHHIIiiII", 40, w, h, 1, 24, 0, img, 2835, 2835, 0, 0))
    left = img
    while left:
        k = min(left, 1 << 24); f.write(os.urandom(k)); left -= k
PY
	cat $MI/wc.txt $MI/hist2g.bmp > /dev/null
}

# ---- Exim -------------------------------------------------------------------------
# Exim's AppArmor profile allows its spool and log only under these paths.
EXS=/var/spool/exim4/bench
exim_up() {
	# 8 GiB and 4 s per point (EXIM_S): a message takes about 12 KiB of spool
	# and 75 k messages/s fill 4 GiB within 5 s (run m1 measured only that).
	tmpmount $EXS 8G 4m; rm -f /var/log/exim4/bench_*log
	mkdir -p $EXS/input $EXS/msglog $EXS/db; chown -R Debian-exim:Debian-exim $EXS
	cat > /etc/exim4/bench.conf <<EXC
primary_hostname = bench.local
qualify_domain = bench.local
spool_directory = $EXS
log_file_path = /var/log/exim4/bench_%slog
log_selector = -all
daemon_smtp_ports = 2525
local_interfaces = 127.0.0.1
queue_only = true
smtp_accept_max = 4096
smtp_accept_max_per_connection = 0
smtp_accept_queue_per_connection = 0
smtp_connect_backlog = 1024
host_lookup =
rfc1413_hosts =
acl_smtp_rcpt = acl_check_rcpt
acl_smtp_data = acl_check_data
begin acl
acl_check_rcpt:
  accept
acl_check_data:
  accept
begin routers
begin transports
EXC
	grep -qx /etc/exim4/bench.conf /etc/exim4/trusted_configs 2>/dev/null || echo /etc/exim4/bench.conf >> /etc/exim4/trusted_configs
	exim4 -C /etc/exim4/bench.conf -bd > $O/tmp/exim.out 2>&1 &
	for i in $(seq 30); do python3 -c "import socket; socket.create_connection(('127.0.0.1', 2525), 1).close()" 2>/dev/null && return 0; sleep 0.5; done
	return 1
}
exim_down() { pkill -x exim4; for i in $(seq 30); do pgrep -x exim4 > /dev/null || break; sleep 1; done; pkill -9 -x exim4; tmpclean $EXS; }
exim1() {	# N: messages per second over EXIM_S s, N clients with persistent connections
	python3 - $1 ${EXIM_S:-4} <<'PY'
import multiprocessing as mp, os, smtplib, sys, time
n, secs = int(sys.argv[1]), float(sys.argv[2])
body = ("Subject: bench\r\n\r\n" + "x" * 1000 + "\r\n").encode()
def work(i, q, start, stop):
    os.sched_setaffinity(0, {i % os.cpu_count()})
    def conn():
        c = smtplib.SMTP("127.0.0.1", 2525, timeout=30); c.ehlo("c%d" % i); return c
    s = conn(); k = 0
    while time.time() < start: time.sleep(0.001)
    while time.time() < stop:
        try:
            s.sendmail("a%d@bench.local" % i, ["b@bench.local"], body); k += 1
        except (smtplib.SMTPException, OSError):
            try: s.close()
            except Exception: pass
            s = conn()
    try: s.quit()
    except Exception: pass
    q.put(k)
mp.set_start_method("fork")
q = mp.Queue(); start = time.time() + 2; stop = start + secs
ps = [mp.Process(target=work, args=(i, q, start, stop)) for i in range(n)]
for p in ps: p.start()
tot = sum(q.get() for _ in ps)
for p in ps: p.join()
print("%.0f" % (tot / secs))
PY
}

# ---- AFL ---------------------------------------------------------------------------
AF=$O/afl
afl_prep() {
	mkdir -p $AF/in; echo "hello" > $AF/in/seed
	cat > $AF/target.c <<'TGT'
#include <stdio.h>
#include <string.h>
#include <unistd.h>
int main(void)
{
	char buf[256] = { 0 };
	ssize_t n = read(0, buf, sizeof(buf) - 1);
	int s = 0;
	for (ssize_t i = 0; i < n; i++) {
		if (buf[i] == 'k') s += 1;
		else if (buf[i] == 'd' && s == 1) s += 2;
		else if (buf[i] == 'l' && s == 3) s += 4;
		else if (buf[i] == '!' && s == 7) return 2;
		else s = 0;
	}
	return 0;
}
TGT
	AFL_QUIET=1 afl-cc -O1 -o $AF/target $AF/target.c > $O/tmp/aflcc.out 2>&1
}
afl1() {	# N: executions per second of N instances over D s
	local i
	echo core > /proc/sys/kernel/core_pattern
	rm -rf $AF/out; tmpmount $AF/tmpo 2G
	export AFL_SKIP_CPUFREQ=1 AFL_I_DONT_CARE_ABOUT_MISSING_CRASHES=1 AFL_NO_UI=1 AFL_QUIET=1 AFL_FAST_CAL=1 AFL_NO_AFFINITY=1
	for i in $(seq 0 $(($1 - 1))); do
		if [ $i = 0 ]; then r="-M f0"; else r="-S f$i"; fi
		taskset -c $i timeout $((D + 15)) afl-fuzz -i $AF/in -o $AF/tmpo/out $r -V $((D + 5)) -- $AF/target > /dev/null 2>&1 &
	done
	wait
	cat $AF/tmpo/out/*/fuzzer_stats 2>/dev/null | awk -F: '/^execs_done/ {e+=$2} /^run_time/ {t+=$2; k++} END {if (k) printf "%.0f\n", e / (t / k); else print 0}'
	tmpclean $AF/tmpo
}

# ---- PHP-FPM + OPcache behind nginx ----------------------------------------------
PH=/srv/m2php	# readable by www-data (php-fpm workers, nginx workers)
php1() {	# N children
	local v=$(ls /etc/php | sort -V | tail -1)
	mkdir -p $PH/www $PH/run
	cat > $PH/www/api.php <<'PHP'
<?php
$items = [];
for ($i = 0; $i < 200; $i++) { $items[] = ['id' => $i, 'name' => "item$i", 'v' => ($i * 7919) % 1000]; }
usort($items, fn($a, $b) => $a['v'] <=> $b['v']);
header('Content-Type: application/json');
echo json_encode(array_slice($items, 0, 20));
PHP
	cat > $PH/fpm.conf <<FPM
[global]
pid = $PH/run/fpm.pid
error_log = $PH/run/fpm.log
daemonize = no
[bench]
user = www-data
group = www-data
listen = $PH/run/fpm.sock
listen.owner = www-data
listen.group = www-data
listen.backlog = 4096
pm = static
pm.max_children = $1
php_admin_value[opcache.enable] = 1
php_admin_value[opcache.validate_timestamps] = 0
FPM
	cat > $PH/nginx.conf <<NGX
user www-data;
worker_processes 8;
pid $PH/run/nginx.pid;
error_log $PH/run/nginx.err;
events { worker_connections 4096; }
http { access_log off;
	server { listen 127.0.0.1:8083; root $PH/www;
		location ~ \.php\$ { include /etc/nginx/fastcgi_params; fastcgi_param SCRIPT_FILENAME \$document_root\$fastcgi_script_name; fastcgi_pass unix:$PH/run/fpm.sock; } } }
NGX
	php-fpm$v -y $PH/fpm.conf -c /etc/php/$v/fpm/php.ini > $PH/run/fpm.out 2>&1 &
	sleep 2; chmod 755 $PH $PH/www; chmod 644 $PH/www/api.php
	nginx -c $PH/nginx.conf -p $PH/run || { echo 0; pkill -f "php-fpm: master"; return; }
	sleep 1
	[ "$(curl -s -o $O/tmp/php.body -w "%{http_code}" http://127.0.0.1:8083/api.php)" = 200 ] || { echo 0; nginx -c $PH/nginx.conf -p $PH/run -s quit > /dev/null 2>&1; kill $(cat $PH/run/fpm.pid) 2>/dev/null; sleep 2; return; }
	/root/appbench/wrk/wrk -t8 -c256 -d3s http://127.0.0.1:8083/api.php > /dev/null 2>&1	# warm OPcache
	/root/appbench/wrk/wrk -t8 -c256 -d${D}s http://127.0.0.1:8083/api.php 2>&1 | sed -n 's/^Requests\/sec: *//p'
	nginx -c $PH/nginx.conf -p $PH/run -s quit > /dev/null 2>&1; sleep 1; pkill -x nginx
	kill $(cat $PH/run/fpm.pid) 2>/dev/null; sleep 2; pkill -9 -f "php-fpm: "
}

# ---- mergerfs ----------------------------------------------------------------------
MF=$O/mfs
mfs_prep() {
	tmpmount $MF 6G 3m; mkdir -p $MF/b1 $MF/b2 $MF/m
	# 60 disjoint directories of about 3000 entries each, half in each branch
	for i in $(seq 0 59); do
		b=$MF/b$(( i % 2 + 1 )); mkdir -p $b/d$i
		(cd /usr/share && find . -maxdepth 4 -type d 2>/dev/null | head -400 | while read x; do mkdir -p "$b/d$i/$x"; done)
		(cd $b/d$i && find . -maxdepth 4 -type d | head -400 | while read x; do touch "$x"/f1 "$x"/f2 "$x"/f3 "$x"/f4 "$x"/f5 "$x"/f6; done)
	done
}
mfs1() {	# OPTS N: du runs per second over D s, N processes on disjoint directories
	local i
	mountpoint -q $MF/m && umount $MF/m
	mergerfs -o "$1,allow_other" $MF/b1:$MF/b2 $MF/m || { echo 0; return; }
	for i in $(seq 0 $(($2 - 1))); do du -s $MF/m/d$i > /dev/null; done	# hot
	for i in $(seq 0 $(($2 - 1))); do
		( k=0; e=$(( $(date +%s) + D )); while [ $(date +%s) -lt $e ]; do taskset -c $i du -s $MF/m/d$i > /dev/null; k=$((k + 1)); done; echo $k > $O/tmp/mf.$i ) &
	done
	wait
	cat $O/tmp/mf.* | awk -v d=$D '{s+=$1} END {printf "%.2f\n", s / d}'; rm -f $O/tmp/mf.*
	umount $MF/m
}

# ---- nginx reverse proxy cache fill ------------------------------------------------
NC=$O/ngc
ngc1() {	# LEVELS(flat|l12) N
	local lv=""; [ $1 = l12 ] && lv="levels=1:2"
	tmpmount $NC 6G 4m; mkdir -p $NC/cache $NC/up $NC/run
	head -c 4096 /dev/urandom | base64 -w 0 | head -c 4096 > $NC/up/obj
	cat > $NC/nginx.conf <<NGX
worker_processes $2;
pid $NC/run/nginx.pid;
error_log $NC/run/err.log;
events { worker_connections 4096; }
http { access_log off;
	proxy_cache_path $NC/cache $lv keys_zone=c:256m max_size=5g inactive=1h use_temp_path=off;
	server { listen 127.0.0.1:8091; root $NC/up;
		location / { try_files /obj =404; expires 1h; } }
	upstream up { server 127.0.0.1:8091; keepalive 128; }
	server { listen 127.0.0.1:8090 reuseport;
		location / { proxy_pass http://up; proxy_http_version 1.1; proxy_set_header Connection "";
			proxy_cache c; proxy_cache_valid 200 1h; proxy_cache_lock off; } } }
NGX
	cat > $NC/uniq.lua <<'LUA'
local c = 0
local tid = 0
setup = function(thread) tid = tid + 1; thread:set("tid", tid) end
request = function()
	c = c + 1
	return wrk.format("GET", "/o/" .. tid .. "/" .. c)
end
LUA
	nginx -c $NC/nginx.conf -p $NC/run || { echo 0; tmpclean $NC; return; }
	sleep 1
	/root/appbench/wrk/wrk -t8 -c256 -d${D}s -s $NC/uniq.lua http://127.0.0.1:8090/ 2>&1 | sed -n 's/^Requests\/sec: *//p'
	nginx -c $NC/nginx.conf -p $NC/run -s quit > /dev/null 2>&1; sleep 2; pkill -x nginx
	tmpclean $NC
}

# ---- vips (Ubuntu's libvips-tools; PARSEC's vips needs a download that was not allowed) ----
VI=$O/vips
vips_prep() {
	tmpmount $VI 4G
	vips gaussnoise $VI/g.v 12000 12000 --mean 128 --sigma 40 && vips cast $VI/g.v $VI/u.v uchar &&
		vips bandjoin "$VI/u.v $VI/u.v $VI/u.v" $VI/j.v && vips copy $VI/j.v $VI/in.v --interpretation srgb &&
		rm -f $VI/g.v $VI/u.v $VI/j.v
}
vips1() {	# N threads: runs per second of sharpen + resize of a 12000x12000 RGB image
	local t0 t1
	t0=$(date +%s.%N)
	VIPS_CONCURRENCY=$1 taskset -c 0-$(($1 - 1)) vips sharpen $VI/in.v $VI/s.v && rm -f $VI/s.v &&
	VIPS_CONCURRENCY=$1 taskset -c 0-$(($1 - 1)) vips resize $VI/in.v $VI/r.v 0.9 && rm -f $VI/r.v || { echo 0; return; }
	t1=$(date +%s.%N)
	awk -v a=$t0 -v b=$t1 'BEGIN {printf "%.4f\n", 1 / (b - a)}'
}

# ---- PARSEC 3.0 dedup and vips, simlarge inputs (downloaded with the user's permission) ----
PS3=/root/parsec-3.0; PW=$O/parsec
parsec_prep() {
	tmpmount $PW 3G
	tar xf $PS3/pkgs/kernels/dedup/inputs/input_simlarge.tar -C $PW &&	# media.dat
	tar xf $PS3/pkgs/apps/vips/inputs/input_simlarge.tar -C $PW		# bigben_2662x5500.v
}
parsec1() {	# dedup|vips N: runs per second, repeated for D seconds (PARSEC's simlarge.runconf arguments)
	local t0 t1 k=0
	cd $PW
	t0=$(date +%s.%N); t1=$t0
	while awk -v a=$t0 -v b=$t1 -v d=$D 'BEGIN {exit !(b - a < d)}'; do
		if [ $1 = dedup ]; then
			taskset -c 0-$(( ($2 > 60 ? 60 : $2) - 1 )) $PS3/pkgs/kernels/dedup/inst/amd64-linux.gcc/bin/dedup -c -p -v -t $2 \
				-i media.dat -o output.dat.ddp > $O/tmp/parsec.out 2>&1 || { echo 0; cd /; return; }
			rm -f output.dat.ddp
		else
			IM_CONCURRENCY=$2 taskset -c 0-$(( ($2 > 60 ? 60 : $2) - 1 )) $PS3/pkgs/apps/vips/inst/amd64-linux.gcc/bin/vips \
				im_benchmark bigben_2662x5500.v output.v > $O/tmp/parsec.out 2>&1 || { echo 0; cd /; return; }
			rm -f output.v
		fi
		k=$((k + 1)); t1=$(date +%s.%N)
	done
	cd /; awk -v a=$t0 -v b=$t1 -v k=$k 'BEGIN {printf "%.4f\n", k / (b - a)}'
}

# ---- Samba: byte-range locks over SMB ------------------------------------------------
SM=$O/smb; SH=/srv/m2smb; SMNT=/mnt/m2smb; SMAX=0
smb_up() {	# smbd on 127.0.0.1:445, state and share on tmpfs, guest access, no oplocks or leases
	smb_down
	tmpmount $SM 1G; tmpmount $SH 2G; chmod 1777 $SH
	mkdir -p $SM/lock $SM/state $SM/cache $SM/private $SM/pid $SM/log $SM/ncalrpc
	cat > $SM/smb.conf <<SMBCONF
[global]
	server role = standalone server
	interfaces = lo
	bind interfaces only = yes
	smb ports = 445
	disable netbios = yes
	server min protocol = NT1
	map to guest = Bad User
	guest account = nobody
	lock directory = $SM/lock
	state directory = $SM/state
	cache directory = $SM/cache
	private dir = $SM/private
	pid directory = $SM/pid
	ncalrpc dir = $SM/ncalrpc
	log file = $SM/log/%m.log
	log level = 0
	load printers = no
	printing = bsd
	printcap name = /dev/null
	disable spoolss = yes
	smb2 leases = no
	kernel oplocks = no
[bench]
	path = $SH
	guest ok = yes
	guest only = yes
	read only = no
	force user = root
	oplocks = no
	level2 oplocks = no
SMBCONF
	smbd -D -s $SM/smb.conf || return 1
	local i; for i in $(seq 30); do ss -ltn | grep -q '127.0.0.1:445 ' && return 0; sleep 1; done
	return 1
}
smb_mount() {	# N: mounts 0..N-1, each with its own connection (nosharesock)
	local i
	mkdir -p $SMNT
	for i in $(seq $SMAX $(($1 - 1))); do
		mkdir -p $SMNT/$i
		mount -t cifs //127.0.0.1/bench $SMNT/$i -o guest,vers=3.1.1,nosharesock,cache=none,nolease,actimeo=0 || return 1
	done
	[ $1 -gt $SMAX ] && SMAX=$1; return 0
}
smb_down() {
	local m p
	for m in $SMNT/*; do mountpoint -q $m && { umount $m 2>/dev/null || umount -l $m; }; done
	SMAX=0
	for p in $SM/pid/*.pid; do [ -s $p ] && kill $(cat $p) 2>/dev/null; done
	for p in $(seq 30); do pgrep -x smbd > /dev/null || break; sleep 1; done
	pgrep -x smbd > /dev/null && pkill -9 -x smbd
	tmpclean $SH; tmpclean $SM
}
smbbrl1() {	# N: worker i on mount i, its own range of one file
	local i
	rm -f $O/tmp/brl.*
	for i in $(seq 0 $(($1 - 1))); do $O/brl $SMNT/$i/brl.dat $i $D > $O/tmp/brl.$i & done
	wait
	awk '{n += $1; if ($2 > t) t = $2} END {if (NR == '$1' && t > 0) printf "%.0f\n", n / t; else print 0}' $O/tmp/brl.*
}
smblb1() {	# N: smbtorture raw.bench-lock with N connections
	timeout $((D + 60)) smbtorture //127.0.0.1/bench -U% --option=torture:nprocs=$1 --option=torture:timelimit=$D \
		--option='client min protocol=NT1' --option='client max protocol=NT1' raw.bench-lock > $O/tmp/lb.out 2>&1
	grep -q '^success: bench-lock' $O/tmp/lb.out || { echo 0; return; }
	awk -v d=$D '/^\[[0-9]+\] [0-9]+ ops$/ {n += $2} END {printf "%.0f\n", n / d}' $O/tmp/lb.out
}

# ---- dbench -----------------------------------------------------------------------
DB=$O/dbfs
db_fs() {	# tmpfs|ext4: a fresh file system at $DB
	cd /; tmpclean $DB; lsmod | grep -q "^brd" && rmmod brd
	if [ $1 = tmpfs ]; then tmpmount $DB 12G 4194304
	else modprobe brd rd_nr=1 rd_size=$((8 << 20)) && mkfs.ext4 -q -F /dev/ram0 && mkdir -p $DB && mount /dev/ram0 $DB
	fi
}
db_down() { cd /; tmpclean $DB; lsmod | grep -q "^brd" && rmmod brd; true; }
dbench1() {	# N
	timeout $((D + 180)) $B/dbench/dbench -B fileio -c $B/dbench/loadfiles/client.load -D $DB -t $D $1 2>&1 | \
		awk '/^Throughput/ {print $2}'
}

# ---- rsync incremental snapshots ---------------------------------------------------
RS=$O/rs; RK=${RS_K:-4000}
rs_prep() {	# 60 source directories of RK files (512 bytes), and PREV holding all of them (hard links)
	tmpmount $RS 12G 8388608
	python3 -I - $RS $RK <<'PY' || return 1
import os, sys
r, k = sys.argv[1], int(sys.argv[2]); b = b"x" * 512
for j in range(60):
    d = f"{r}/src/{j}"; os.makedirs(d)
    for i in range(k):
        with open(f"{d}/f{j:02d}_{i:05d}", "wb") as f:
            f.write(b)
PY
	mkdir $RS/prev; local j; for j in $(seq 0 59); do cp -al $RS/src/$j/. $RS/prev/ || return 1; done
}
rsync1() {	# N: rounds of N jobs into one fresh flat directory, until D seconds of rsync time
	local n=$1 r=0 t=0 t0 t1 j
	while awk -v t=$t -v d=$D 'BEGIN {exit !(t < d)}'; do
		r=$((r + 1)); mkdir $RS/d$r
		t0=$(date +%s.%N)
		for j in $(seq 0 $((n - 1))); do rsync -a --omit-dir-times --link-dest=$RS/prev $RS/src/$j/ $RS/d$r/ & done
		wait
		t1=$(date +%s.%N)
		t=$(awk -v t=$t -v a=$t0 -v b=$t1 'BEGIN {print t + b - a}')
		[ $r = 1 ] && echo "round 1: $(ls -f $RS/d1 | wc -l) entries, links of one: $(stat -c %h $RS/d1/f00_00000)"
		rm -rf $RS/d$r
	done
	awk -v t=$t -v f=$((n * RK * r)) 'BEGIN {printf "%.0f\n", f / t}'
}

# ---- parallel tar extraction ------------------------------------------------------------
TX=$O/tx; TXA=$O/txa/gotest.tar
tx_prep() {
	mkdir -p $O/txa; [ -s $TXA ] || tar -cf $TXA -C /usr/share/go-1.26 test || return 1
	tmpmount $TX 8G 4194304
}
tarx1() {	# N: rounds of N extractions into fresh directories, until D seconds of tar time
	local n=$1 r=0 t=0 t0 t1 j nf
	nf=$(tar -tf $TXA | grep -vc '/$')
	while awk -v t=$t -v d=$D 'BEGIN {exit !(t < d)}'; do
		r=$((r + 1)); for j in $(seq 0 $((n - 1))); do mkdir -p $TX/r$r/$j; done
		t0=$(date +%s.%N)
		for j in $(seq 0 $((n - 1))); do tar -xf $TXA -C $TX/r$r/$j & done
		wait
		t1=$(date +%s.%N)
		t=$(awk -v t=$t -v a=$t0 -v b=$t1 'BEGIN {print t + b - a}')
		[ $r = 1 ] && echo "round 1: $(find $TX/r1 -type f | wc -l) files"
		rm -rf $TX/r$r
	done
	awk -v t=$t -v f=$((n * nf * r)) 'BEGIN {printf "%.0f\n", f / t}'
}

# ---- overlayfs copy-up ---------------------------------------------------------------
OV=$O/ovl; OK=${OVL_K:-2000}
ovl_prep() {	# lower/flat: 60 x OK files of 512 bytes
	tmpmount $OV 8G 8388608
	python3 -I - $OV/lower/flat $OK <<'PY' || return 1
import os, sys
d, k = sys.argv[1], int(sys.argv[2]); b = b"x" * 512
os.makedirs(d)
for j in range(60):
    for i in range(k):
        with open(f"{d}/f{j:02d}_{i:05d}", "wb") as f:
            f.write(b)
PY
}
ovl1() {	# N: rounds with a fresh upper layer: N chown processes over disjoint names
	local n=$1 r=0 t=0 t0 t1 j
	while awk -v t=$t -v d=$D 'BEGIN {exit !(t < d)}'; do
		r=$((r + 1)); rm -rf $OV/upper $OV/work; mkdir -p $OV/upper $OV/work $OV/mnt
		mount -t overlay overlay -o lowerdir=$OV/lower,upperdir=$OV/upper,workdir=$OV/work $OV/mnt || { echo 0; return; }
		t0=$(date +%s.%N)
		for j in $(seq 0 $((n - 1))); do
			seq -f "$OV/mnt/flat/f$(printf %02d $j)_%05g" 0 $((OK - 1)) | xargs chown nobody:nogroup &
		done
		wait
		t1=$(date +%s.%N)
		t=$(awk -v t=$t -v a=$t0 -v b=$t1 'BEGIN {print t + b - a}')
		[ $r = 1 ] && echo "round 1: $(ls -f $OV/upper/flat | wc -l) entries in the upper layer"
		umount $OV/mnt
	done
	rm -rf $OV/upper $OV/work
	awk -v t=$t -v f=$((n * OK * r)) 'BEGIN {printf "%.0f\n", f / t}'
}

# ---- log follower over many appending services -----------------------------------
LT=$O/logs
logtail1() {	# N
	local n=$1 j tp
	tmpclean $LT; tmpmount $LT 4G
	for j in $(seq 0 $((n - 1))); do : > $LT/svc$j.log; done
	tail -F -q -n0 $LT/svc*.log > /dev/null 2>&1 & tp=$!
	sleep 1
	rm -f $O/tmp/app.*
	for j in $(seq 0 $((n - 1))); do $O/append $LT/svc$j.log $D > $O/tmp/app.$j & done
	wait $(jobs -p | grep -vx $tp)
	kill $tp; wait $tp 2>/dev/null
	tmpclean $LT
	awk '{n += $1; if ($2 > t) t = $2} END {if (NR == '$n' && t > 0) printf "%.0f\n", n / t; else print 0}' $O/tmp/app.*
}

# ---- container start storm -----------------------------------------------------------
CT=$O/ctr
ctr_prep() {	# the shared lower layer (busybox) and an OCI config from `runc spec`
	tmpmount $CT 6G 2097152
	mkdir -p $CT/rootfs/bin $CT/rootfs/proc $CT/rootfs/dev $CT/rootfs/sys $CT/rootfs/tmp $CT/rootfs/etc $CT/b $CT/u
	cp /bin/busybox $CT/rootfs/bin/busybox || return 1
	ln -s busybox $CT/rootfs/bin/sh; ln -s busybox $CT/rootfs/bin/true
	(cd $CT && rm -f config.json && runc spec) || return 1
	python3 -I - $CT/config.json <<'PY' || return 1
import json, sys
p = sys.argv[1]; c = json.load(open(p))
c["process"]["args"] = ["/bin/true"]
c["process"]["terminal"] = False
c["root"] = {"path": "rootfs", "readonly": False}
json.dump(c, open(p, "w"), indent=1)
PY
}
ctr1() {	# RUNTIME N: N launchers for D seconds
	local j
	rm -f $O/tmp/ctr.*
	for j in $(seq 0 $(($2 - 1))); do python3 -I $X/ctr_loop.py $1 $CT $j $D > $O/tmp/ctr.$j 2>&1 & done
	wait
	awk '{ok += $1; bad += $2; if ($3 > t) t = $3} END {if (NR == '$2' && t > 0) printf "failed %d\n%.1f\n", bad, ok / t; else print 0}' $O/tmp/ctr.*
}

# ---- git parallel checkout ---------------------------------------------------------
GT=/root/m2git
git_prep() {
	[ -d $GT/flat.git ] && [ -d $GT/tree.git ] && return
	mkdir -p $GT
	local fb=$(ls -d /usr/lib/go-*/test/fixedbugs /usr/share/go-*/test/fixedbugs 2>/dev/null | head -1)
	rm -rf $GT/flatsrc; mkdir -p $GT/flatsrc
	if [ -n "$fb" ]; then cp -r $fb $GT/flatsrc/fixedbugs; else echo "no fixedbugs" > $O/tmp/git-flat-source; fi
	(cd $GT/flatsrc && git init -q && git add -A && git -c user.email=b@b -c user.name=b commit -qm f && git clone -q --bare . $GT/flat.git)
	rm -rf $GT/treesrc; cp -r /mnt/kdlock-builds/kda/src $GT/treesrc 2>/dev/null; rm -rf $GT/treesrc/.git
	(cd $GT/treesrc && git init -q && git add -A && git -c user.email=b@b -c user.name=b commit -qm t && git clone -q --bare . $GT/tree.git)
	rm -rf $GT/flatsrc $GT/treesrc
}
git1() {	# REPO N: files per second of a checkout with N workers into an empty directory
	local d=$O/gitco t0 t1 nf
	tmpmount $d 4G 2m
	git clone -q --no-checkout $GT/$1.git $d/w
	nf=$(git -C $d/w ls-tree -r --name-only HEAD | wc -l)
	t0=$(date +%s.%N)
	git -C $d/w -c checkout.workers=$2 -c checkout.thresholdForParallelism=1 checkout -q -f HEAD
	t1=$(date +%s.%N)
	tmpclean $d
	awk -v a=$t0 -v b=$t1 -v n=$nf 'BEGIN {printf "%.0f\n", n / (b - a)}'
}

for a in $APPS; do
	case $a in
	fb-*) for n in $W; do point $a $n fb1 ${a#fb-} $n; done;;
	metis-wc|metis-hist) metis_prep; for n in $W; do point $a $n metis1 ${a#metis-} $n; done;;
	exim) for n in $W; do	# a fresh spool for every point
		exim_up || { echo "$TAG $MODE exim setup failed" >> $O/runs.txt; exim_down; break; }
		point exim $n exim1 $n; exim_down
	      done;;
	afl) [ -x $AF/target ] || afl_prep; for n in $W; do point afl $n afl1 $n; done;;
	phpfpm) for n in $W; do point phpfpm $n php1 $n; done;;
	mergerfs-attr0) mfs_prep; for n in $W; do point $a $n mfs1 cache.attr=0 $n; done;;
	mergerfs-default) [ -d $MF/b1 ] || mfs_prep; for n in $W; do point $a $n mfs1 defaults $n; done; tmpclean $MF;;
	ngxcache-flat) for n in $W; do point $a $n ngc1 flat $n; done;;
	ngxcache-l12) for n in $W; do point $a $n ngc1 l12 $n; done;;
	parsec-dedup|parsec-vips) [ -s $PW/media.dat ] || parsec_prep || { echo "$TAG $MODE parsec setup failed" >> $O/runs.txt; continue; }
	      for n in $W; do point $a $n parsec1 ${a#parsec-} $n; done;;
	vips) vips_prep || { echo "$TAG $MODE vips setup failed" >> $O/runs.txt; continue; }
	      for n in $W; do point vips $n vips1 $n; done; tmpclean $VI;;
	gitco-flat|gitco-tree) git_prep; for n in $W; do point $a $n git1 ${a#gitco-} $n; done;;
	smb-brl|smb-lockbench)
	      [ -x $O/brl ] || gcc -O2 -o $O/brl $X/brl.c || { echo "$TAG $MODE brl build failed" >> $O/runs.txt; continue; }
	      smb_up || { echo "$TAG $MODE smb setup failed" >> $O/runs.txt; smb_down; continue; }
	      for n in $W; do
		if [ $a = smb-brl ]; then
			smb_mount $n || { echo "$TAG $MODE smb mount failed" >> $O/runs.txt; break; }
			point $a $n smbbrl1 $n
		else
			point $a $n smblb1 $n
		fi
	      done; smb_down;;
	dbench-tmpfs|dbench-ext4) for n in $W; do db_fs ${a#dbench-} || { echo "$TAG $MODE dbench fs failed" >> $O/runs.txt; break; }
		point $a $n dbench1 $n; done; db_down;;
	rsync-link) [ -d $RS/prev ] || rs_prep || { echo "$TAG $MODE rsync setup failed" >> $O/runs.txt; continue; }
	      for n in $W; do point $a $n rsync1 $n; done;;
	tar-x) tx_prep || { echo "$TAG $MODE tar setup failed" >> $O/runs.txt; continue; }
	      for n in $W; do point $a $n tarx1 $n; done; tmpclean $TX;;
	ovl-chown) [ -d $OV/lower/flat ] || ovl_prep || { echo "$TAG $MODE overlay setup failed" >> $O/runs.txt; continue; }
	      for n in $W; do point $a $n ovl1 $n; done;;
	logtail) [ -x $O/append ] || gcc -O2 -o $O/append $X/append.c || { echo "$TAG $MODE append build failed" >> $O/runs.txt; continue; }
	      for n in $W; do point $a $n logtail1 $n; done;;
	ctr-runc|ctr-crun) [ -s $CT/config.json ] || ctr_prep || { echo "$TAG $MODE container setup failed" >> $O/runs.txt; continue; }
	      for n in $W; do point $a $n ctr1 ${a#ctr-} $n; done;;
	esac
done
echo "M2_DONE $TAG $MODE $(date +%T) complaints $(cx)" >> $O/runs.txt
