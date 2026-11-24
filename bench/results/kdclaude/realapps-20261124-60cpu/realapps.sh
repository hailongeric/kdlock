#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# realapps.sh MODE TAG: real applications already installed in the guest (no
# workload generators, nothing downloaded) at N workers: Linux kernel build
# (make -jN vmlinux, defconfig, objects on tmpfs), git grep --threads=N and
# git status over a local repository of the kernel tree, zstd -TN and
# xz -TN of a tar of the kernel tree. Value: operations per hour or MB/s
# (higher is better). MODE off/native: as is; on: the daemon runs. With
# KSAMPLE=N a ksample profile (5 s, no side-band events) is taken during
# the N-worker point. One line per point in /root/real/runs.txt.
MODE=${1:?mode}; TAG=${2:?tag}
O=/root/real; mkdir -p $O/prof
W=${RA_WORKERS:-"8 32 60"}
APPS=${RA_APPS:-"kbuild gitgrep gitstatus zstd xz"}
SRC=/root/appbench/text/linux T=/root/realtmp
B=/root/host_fs/kdlock/bench/vm
st() { [ -r /sys/kernel/debug/kdlock_stats ] && awk '$1~/^(delegated|handback|hb_frontier|hb_user|hb_miss|sessions)$/{printf "%s %s ", $1, $2}' /sys/kernel/debug/kdlock_stats; }
setup() {
	mkdir -p $T
	mountpoint -q $T || mount -t tmpfs -o size=24G tmpfs $T
	[ -f $T/linux.tar ] || tar cf $T/linux.tar -C $(dirname $SRC) linux
	if [ ! -d $T/gitlinux/.git ]; then
		cp -a $SRC $T/gitlinux && cd $T/gitlinux && git init -q && git add -A &&
		git -c user.name=bench -c user.email=bench@localhost commit -qm tree && git gc -q
		cd /
	fi
}
timed() {	# timed CMD...: seconds
	local t0=$(date +%s.%N)
	"$@" > /dev/null 2>&1 || { echo 0; return; }
	echo "$(date +%s.%N) - $t0" | bc -l
}
rate() { [ "$1" = 0 ] && echo 0 || echo "$2 / $1" | bc -l; }
run() {	# run APP N: prints value unit
	local s
	case $1 in
	kbuild)
		mkdir -p $T/kb; mountpoint -q $T/kb && umount $T/kb; mount -t tmpfs -o size=12G tmpfs $T/kb
		make -C $SRC O=$T/kb defconfig > /dev/null 2>&1
		s=$(timed make -C $SRC O=$T/kb -j$2 vmlinux); umount $T/kb
		echo "$(rate $s 3600) builds/h";;
	gitgrep)
		cd $T/gitlinux; s=$(timed git grep --threads=$2 -c -E "spin_lock|mutex_lock" HEAD); cd /
		echo "$(rate $s 3600) greps/h";;
	gitstatus)
		cd $T/gitlinux; s=$(timed git -c core.preloadIndex=true -c index.threads=$2 status --porcelain); cd /
		echo "$(rate $s 3600) status/h";;
	zstd)
		s=$(timed zstd -q -T$2 -3 -c $T/linux.tar)
		echo "$(rate $s $(( $(stat -c %s $T/linux.tar) / 1048576 ))) MB/s";;
	xz)
		s=$(timed xz -T$2 -0 -c $T/linux.tar)
		echo "$(rate $s $(( $(stat -c %s $T/linux.tar) / 1048576 ))) MB/s";;
	esac
}
setup
gcc -O2 -Wall -o /root/ksample $B/ksample.c 2>/dev/null
for a in $APPS; do
	for n in $W; do
		s0=$(st)
		if [ "${KSAMPLE:-0}" = $n ]; then
			( run $a $n > $O/tmp.$$ ) &
			p=$!
			sleep 2
			/root/ksample -d 4 > $O/prof/$TAG-$MODE-$a-$n.samples
			wait $p
			r=$(cat $O/tmp.$$)
		else
			r=$(run $a $n)
		fi
		echo "$TAG $MODE $a $n $r | $s0| $(st)" >> $O/runs.txt
	done
done
echo "RA_DONE $TAG $MODE $(date +%T)" >> $O/runs.txt
