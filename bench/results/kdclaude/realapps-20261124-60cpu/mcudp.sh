#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# mcudp.sh MODE TAG: memcached 1.6.39 serving UDP (-U, TCP off) with N worker
# threads pinned to CPUs 0..N-1; they all read the one UDP socket memcached
# dup()s for them. Load: bench/mc_udp_client.c, 16 threads on CPUs 48-63,
# 16 gets in flight each, 10000 keys of 32 bytes. N = 4 8 16 24 32 40 48
# (memcached's CPUs stay apart from the client's). MODE off/native/on as
# realapps.sh (on: the daemon runs). With KSAMPLE=N a ksample profile is
# taken during that point. Lines in /root/real/runs.txt.
MODE=${1:?mode}; TAG=${2:?tag}
O=/root/real; mkdir -p $O/prof
B=/root/lkpbench S=/root/host_fs/kdlock/bench
W=${MC_WORKERS:-"4 8 16 24 32 40 48"}
st() { [ -r /sys/kernel/debug/kdlock_stats ] && awk '$1~/^(delegated|handback|hb_frontier|hb_user|hb_miss|sessions)$/{printf "%s %s ", $1, $2}' /sys/kernel/debug/kdlock_stats; }
gcc -O2 -Wall -pthread -o /root/mc_udp_client $S/mc_udp_client.c || exit 1
gcc -O2 -Wall -o /root/ksample $S/vm/ksample.c 2>/dev/null
for n in $W; do
	taskset -c 0-$((n - 1)) $B/memcached-1.6.39/memcached -u root -U 11411 -p 0 -t $n -m 1024 -c 4096 &
	m=$!
	sleep 1
	s0=$(st)
	if [ "${KSAMPLE:-0}" = $n ]; then
		( /root/mc_udp_client -s 127.0.0.1 -u 11411 -t 16 -c 48 -w 16 -d 10 > $O/mc.out 2>&1 ) &
		p=$!; sleep 6; /root/ksample -d 4 > $O/prof/$TAG-$MODE-mcudp-$n.samples; wait $p
	else
		/root/mc_udp_client -s 127.0.0.1 -u 11411 -t 16 -c 48 -w 16 -d 10 > $O/mc.out 2>&1
	fi
	kill $m; wait $m 2>/dev/null
	echo "$TAG $MODE mcudp $n $(sed -n 's/^average://p' $O/mc.out) gets/s $(head -1 $O/mc.out) | $s0| $(st)" >> $O/runs.txt
done
echo "MC_DONE $TAG $MODE $(date +%T)" >> $O/runs.txt
