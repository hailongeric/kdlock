#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# prof60.sh MODE TAG: each benchmark (and the shared UDP socket) once at 60 workers, longer than a
# measured point, with a 4 s system-wide profile in the middle of it:
# flat profile and the call chains into the lock wait paths
# (/root/tr/prof/TAG-MODE-NAME.txt and .callers.txt), and the kd counters
# over the run. MODE native, off or on (on: the daemon with the state in
# KD_STATE). Adapted from deleg-analysis-20261123-64cpu/prof_pass.sh.
MODE=${1:?mode}; TAG=${2:?tag}
R=$(cd "$(dirname "$0")" && pwd)/..
O=/root/tr/prof; mkdir -p $O
st() { [ -r /sys/kernel/debug/kdlock_stats ] || return; awk '$1~/^(delegated|handback|hb_frontier|hb_miss|hb_pinned|sessions|offered|plain)$/{printf "%s %s ", $1, $2}' /sys/kernel/debug/kdlock_stats; }
SYMS=native_queued_spin_lock_slowpath,osq_lock,rwsem_down_write_slowpath,rwsem_down_read_slowpath,kd_q_lock_slow,kd_wait_sleepable,kd_wait_spin,kd_rwsem_spin_for,kd_mutex_sleep,kd_rw_era_wait,kd_session,kd_exec_one,kd_q_lock_plain
# prof NAME PATTERN CMD...: start CMD, profile once PATTERN has run 4 s
prof() {
	local name=$1 pat=$2 i f=$O/$TAG-$MODE-$1; shift 2
	( "$@" > $f.out 2>&1 ) &
	local p=$! s0
	for i in $(seq 120); do pgrep -f "$pat" > /dev/null && break; sleep 1; done
	sleep 4
	s0=$(st)
	grep -v "^#" /sys/kernel/debug/kdlock_stats > /root/tr/all0 2>/dev/null
	perf record -a -g -F 499 -o /root/tr/p.data -- sleep 4 > /dev/null 2>&1
	echo "counters over 4 s: before $s0 | after $(st)" > $f.txt
	paste /root/tr/all0 <(grep -v "^#" /sys/kernel/debug/kdlock_stats) | awk '{d=$4-$2; if (d) printf "%s %d ", $1, d}' > $f.stats
	perf report -i /root/tr/p.data --no-children --sort sym --stdio -g none 2>/dev/null |
		grep -E "^# Samples|^[^#]" | grep . | head -40 >> $f.txt
	perf report -i /root/tr/p.data --no-children --sort sym --stdio -g caller,3,callee,function,percent \
		--max-stack 9 -S $SYMS 2>/dev/null | grep -v "^#" | grep . | head -120 > $f.callers.txt
	wait $p
}
. $R/final-20261121-64cpu/set.sh
export WORKERS=60 NS=60 PN=999 LDB_VARIANTS=ivm KD_ALLOW=/root/allow_tr.txt KD_STATE=/root/kds_tr.json
for t in mmap1 mmap2 brk1 lock1; do
	WIS_TESTS=$t WIS_S=16 prof $t "${t}_threads" bash $R/appgrid-20261118-64cpu/app_grid.sh $MODE $TAG-$t wis
done
for t in MWRM MRDM; do
	FX_TYPES=$t FX_S=16 prof fxmark-$t "fxmark --type $t" bash $R/appgrid-20261118-64cpu/app_grid.sh $MODE $TAG-fx$t fxmark
done
WRK_D=16s prof apache "httpd" bash $R/appgrid-20261118-64cpu/app_grid.sh $MODE $TAG-ap apache
prof leveldb "db_bench" bash $R/plain-20261119-64cpu/ivm_apps.sh $MODE $TAG-ldb leveldb
DUR=16 PN=64 ONLY='^fio-randwrite-shared$' prof fio "fio " bash $R/paper-apps-20261120-64cpu/cases.sh $MODE $TAG-fio fio
UDP_S=16 prof udp "udp_shared" bash $R/appgrid-20261118-64cpu/app_grid.sh $MODE $TAG-udp udp
FUTEX_S=16 FUTEX_MODES=wait prof futex-wait "futex_shared" bash $R/appgrid-20261118-64cpu/app_grid.sh $MODE $TAG-fxw futex
FUTEX_S=16 FUTEX_MODES=mutex prof futex-mutex "futex_shared" bash $R/appgrid-20261118-64cpu/app_grid.sh $MODE $TAG-fxm futex
echo "PROF_DONE $(date +%T)" >> $O/$TAG-$MODE.done
