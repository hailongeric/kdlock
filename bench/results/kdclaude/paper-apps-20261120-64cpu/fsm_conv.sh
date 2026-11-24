#!/bin/bash
# fsm_conv.sh TAG: fs_mark with all threads in one tmpfs directory, one daemon session: runs at 32 threads until three
# in a row have no miss (at most 60), then 4-60 threads twice with the daemon, then twice without it.
B=/root/lkpbench; O=/root/paperres; AL=/root/host_fs/kdlock/bench/allow; M=/root/lkpfs; TAG=$1
K="delegated handback hb_frontier hb_miss offered done_in_region hb_region site_retry"
c() { awk -v k=" $K " 'index(k, " " $1 " ") {printf "%s=%s ", $1, $2}' /sys/kernel/debug/kdlock_stats; }
d() { python3 -c 'import sys
a = dict(x.split("=") for x in sys.argv[1].split()); b = dict(x.split("=") for x in sys.argv[2].split())
print(" ".join("%s+%d" % (k, int(b[k]) - int(a.get(k, 0))) for k in b if int(b[k]) != int(a.get(k, 0))))' "$1" "$2"; }
fsm() { mkdir -p $M; mountpoint -q $M && umount $M; mount -t tmpfs -o size=8G tmpfs $M; mkdir -p $M/one
	(cd /root && timeout 300 $B/fs_mark/fs_mark -d $M/one -t $1 -n 4000 -s 0 -L 4 -S 0 2>&1 | awk '/^Average Files\/sec:/ {print $3}')
	cd /; umount $M; }
for a in api torture mm lkp; do cat $AL/$a.txt; done > $O/tmp/conv.allow
(cd /root/host_fs/kdlock/jit || exit 1; setsid nohup /root/kdvenv/bin/python -u kd_daemon.py --state /root/kds_paper.json --allow $O/tmp/conv.allow -v > $O/kdd-$TAG.log 2>&1 < /dev/null &)
sleep 60
z=0
for i in $(seq 60); do
	a=$(c); v=$(fsm 32); x=$(d "$a" "$(c)"); echo "$TAG learn $i 32 $v | $x"
	case "$x" in *hb_miss*) z=0 ;; *) z=$((z + 1)) ;; esac
	[ $z -ge 3 ] && break
done
for r in 1 2; do for n in 4 8 16 32 60; do a=$(c); v=$(fsm $n); echo "$TAG on$r $n $v | $(d "$a" "$(c)")"; done; done
P=$(ps -e -o pid,cmd | awk '/[k]d_daemon.py/ {print $1}' | head -1); kill -INT $P; for j in $(seq 120); do kill -0 $P 2>/dev/null || break; sleep 1; done
for r in 1 2; do for n in 4 8 16 32 60; do v=$(fsm $n); echo "$TAG off$r $n $v"; done; done
echo "FSM_CONV_DONE $TAG"
