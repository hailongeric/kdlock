#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# ldb_wait.sh TAG: what LevelDB readrandom's threads wait for, in the
# IntervalVM configuration (2 M entries of 4 KiB, table cache of 1000
# against about 3 200 tables: "ivm") and with every table open
# ("open50k"), at 4 16 60 threads. Per point: rate, mmap/munmap/futex calls
# per operation (perf stat, 3 s), and 40 samples of every thread's state and
# kernel stack (0.15 s apart): running, waiting for the mmap lock (rwsem
# slow path under mmap/munmap or a fault), waiting in futex (LevelDB's
# mutex), other. The database of ivm_apps.sh (/root/ldb_ivm_pristine).
T=${1:?tag}
A=/root/appbench; B=$A/tclocks/leveldb-1.20/out-static/db_bench; D=/root/ldb_ivm; O=/root/ldbw; mkdir -p $O
mkdir -p $D; mountpoint -q $D && umount $D
mount -t tmpfs -o size=14G tmpfs $D || exit 1
[ -d /root/ldb_ivm_pristine/db ] || { echo "no pristine database" >> $O/$T.txt; exit 1; }
cp -a /root/ldb_ivm_pristine/db $D/db
echo "$T start $(uname -r) $(date +%T) tables $(ls $D/db | grep -cE '\.(ldb|sst)$')" >> $O/$T.txt
for v in ${LW_VARIANTS:-ivm open50k}; do
	o=""; [ $v = open50k ] && o="--open_files=50000"
	for n in ${LW_THREADS:-4 16 60}; do
		taskset -c 0-$((n - 1)) $B --pin_threads=1 --benchmarks=readrandom --use_existing_db=1 \
			--db=$D/db --num=2000000 --value_size=4096 --threads=$n --time_ms=16000 $o > $O/cur.out 2>&1 &
		p=$!
		sleep 5
		pid=$(pgrep -f "db_bench --pin_threads" | head -1)
		perf stat -a -x, -e syscalls:sys_enter_mmap,syscalls:sys_enter_munmap,syscalls:sys_enter_futex,context-switches -o $O/cur.stat -- sleep 3
		: > $O/cur.st
		for k in $(seq 40); do
			for t in /proc/$pid/task/*; do
				s=$(awk '{print $3}' $t/stat 2>/dev/null)
				echo "$s $(tr '\n' ' ' < $t/stack 2>/dev/null)" >> $O/cur.st
			done
			sleep 0.15
		done
		wait $p
		cp $O/cur.st $O/$T-$v-$n.st
		r=$(grep "^readrandom" $O/cur.out); d=$(echo "$r" | sed -n 's/.*micros\/op; (\([0-9]*\)[ )].*/\1/p')
		python3 - $O/cur.stat $O/cur.st "$T $v $n $(( ${d:-0} / 16 ))" >> $O/$T.txt <<'PY'
import collections, sys
ev = {}
for l in open(sys.argv[1]):
    f = l.strip().split(",")
    if len(f) > 2 and f[0] and f[0][0].isdigit(): ev[f[2].split(":")[-1]] = float(f[0]) / 3
head = sys.argv[3]; rate = float(head.split()[-1]) or 1
c = collections.Counter(); n = 0
for l in open(sys.argv[2]):
    st, _, stack = l.partition(" ")
    n += 1
    if st == "R": c["running"] += 1
    elif "rwsem_down_write" in stack or "rwsem_down_read" in stack or "down_write" in stack or "down_read" in stack:
        k = "mmap lock, munmap" if "munmap" in stack else ("mmap lock, mmap" if "mmap" in stack else ("mmap lock, fault" if "fault" in stack else "rwsem, other"))
        c[k] += 1
    elif "futex" in stack: c["futex (LevelDB mutex)"] += 1
    else:
        fr = [x.split("+")[0] for x in stack.split() if x != "[<0>]"]
        c["other: " + (fr[0] if fr else "-")] += 1
share = " ".join("%s=%.0f%%" % (k, 100 * v / n) for k, v in c.most_common(8))
print("%s ops/s | mmap/op %.3f munmap/op %.3f futex/op %.2f cs/op %.2f | %s" % (head, ev.get("sys_enter_mmap", 0) / rate,
      ev.get("sys_enter_munmap", 0) / rate, ev.get("sys_enter_futex", 0) / rate, ev.get("context-switches", 0) / rate, share))
PY
	done
done
umount $D
echo "LW_DONE $T $(date +%T)" >> $O/$T.txt
