#!/bin/bash
# amd_pass.sh native|kd: the AMD round (README.md of this directory), in the guest, in one boot.
#   native  on kdnat21: virt_spin_lock_key, then app_grid.sh native a1 and a2 (wis psearchy)
#   kd      on kdall26: bench module and kdall_check.sh (ERA=0), app_grid.sh off o1 o2,
#           the learning passes on learn1 learn2 (16 48 94 workers), on n1 n2, all with one
#           state file; then per-CPU lock bytes, kernel complaints and kdlock_stats
# Progress in /root/amd/progress.txt; runs in /root/appgrid/runs.txt.
PH=${1:?phase}
O=/root/amd; mkdir -p $O
G=/root/host_fs/kdlock/bench/results/kdclaude/appgrid-20261118-64cpu/app_grid.sh
export WIS_N=48 WORKERS="1 16 32 48 64 80 94" KD_STATE=/root/kds_amd.json
ulimit -c 0
p() { echo "$PH $(date +%T) $*" >> $O/progress.txt; }
# rec PASS: per-CPU lock bytes and the delegation counters after a pass (app_grid.sh writes the
# same after every benchmark of a pass to /root/appgrid/pcpu.txt)
rec() {
	{ echo "== $1 $(date +%T)"; python3 /root/host_fs/kdlock/bench/vm/pcpu.py obj_stock memcg_stock 2>&1
	  grep -E "^(delegated|handback|hb_region|done_in_region) " /sys/kernel/debug/kdlock_stats; } >> $O/pcpu-passes.txt
}
p "start $(uname -r) $(nproc) cpus"
if [ $PH = native ]; then
	python3 /root/skey.py virt_spin_lock_key > $O/skey.txt 2>&1; p "skey: $(tr '\n' ' ' < $O/skey.txt)"
	for t in a1 a2; do bash $G native $t wis psearchy > $O/$t.out 2>&1; p "done $t"; done
else
	rm -rf /root/kdb && mkdir /root/kdb
	rsync -a --exclude="*.o" --exclude=".*" /root/host_fs/kdlock/bench /root/host_fs/kdlock/include /root/kdb/
	make -C /lib/modules/$(uname -r)/build M=/root/kdb/bench modules > /root/kdb/make.log 2>&1 || p "bench build failed"
	sync; insmod /root/kdb/bench/kd_bench.ko || p "insmod failed"
	ERA=0 bash /root/host_fs/kdlock/bench/results/kdclaude/kdall-native-20261117-64cpu/kdall_check.sh amd
	rmmod kd_bench
	rec check
	p "check done: $(grep -E 'exit|complaints|KDC_DONE' /root/kdc6/amd.out | tr '\n' ' ')"
	[ "${STOP_AFTER_CHECK:-0}" = 1 ] && { p "stop after check"; exit 0; }
	for t in o1 o2; do bash $G off $t wis psearchy > $O/$t.out 2>&1; rec $t; p "done $t"; done
	for t in learn1 learn2; do WORKERS="16 48 94" bash $G on $t wis psearchy > $O/$t.out 2>&1; rec $t; p "done $t"; done
	for t in n1 n2; do bash $G on $t wis psearchy > $O/$t.out 2>&1; rec $t; p "done $t"; done
	python3 /root/host_fs/kdlock/bench/vm/pcpu.py obj_stock memcg_stock > $O/pcpu-final.txt 2>&1
	dmesg | grep -ciE "BUG:|lockup|hung_task|blocked for more|rcu.*stall" > $O/complaints-final.txt
	dmesg | grep -iE "BUG:|WARNING:|lockup|hung_task|blocked for more|rcu.*stall" | head -50 >> $O/complaints-final.txt
	cat /sys/kernel/debug/kdlock_stats > $O/kdlock_stats-final.txt
fi
sync
p "AMD_PASS_DONE"
