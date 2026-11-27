#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# ncs_cal.sh TAG: calibration of the work between operations (the non-critical
# section, run_nano.py --post: register-only rounds after each unlock) on the
# native locks of the running native twin (kdnat24). For every profile and
# post value, the native backend at 1-16 workers; the post value that puts the
# native peak near 4 workers is then used for the grid (ncs_grid.sh).
# Builds the bench module with the TCLock backend (tcbuild.sh) and loads it.
# Lines in /root/ncs/TAG.jsonl.
T=${1:?tag}
S=/root/host_fs/kdlock; O=/root/ncs; mkdir -p $O
K=/mnt/kdlock-builds/kda/outnat3
if ! [ -e /dev/kdbench ]; then
	bash $S/bench/vm/tcbuild.sh $K > $O/$T-build.txt 2>&1 || { echo "build failed"; exit 1; }
	for f in spin mutex rwlock rwsem; do insmod /root/tc/$f/*.ko || { echo "insmod $f failed"; exit 1; }; done
	insmod /root/kdbt/bench/kd_bench.ko || { echo "insmod kd_bench failed"; exit 1; }
fi
cd $S/bench
for p in "spin list 2" "spin list 4" "spin list 8" "mutex list 2" "mutex list 8" \
	 "rwlock list 8" "rwsem list 8" "spin ht 1" "mutex ht 1"; do
	set -- $p
	for post in 0 512 1024 2048 4096; do
		python3 run_nano.py --family $1 --layout $2 --lines $3 --backend native --post $post \
			--workers 1 2 3 4 6 8 12 16 --ms 1000 --warmup-ms 300 | \
			python3 -c "import json, sys
for l in sys.stdin:
    d = json.loads(l); d['profile'] = '$1_$2_$3'; print(json.dumps(d))" >> $O/$T.jsonl
	done
done
echo "CAL_DONE $T $(date +%T) complaints $(dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU')" >> $O/$T.txt
