#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# macro.sh TAG: application candidates beyond LevelDB and Apache, at
# 1 8 16 32 48 60 workers (the user, 2026-11-24): filebench fileserver,
# varmail, webserver, webproxy (one process, N threads, on tmpfs), memcached,
# pgbench, dbench, blogbench, sysbench mutex/threads (cases.sh groups) and
# Metis wrmem (app_grid.sh). MACRO_MODE=native: one pass and perf profiles
# at 60 workers (native kernel only: perf record makes kd's mm sites hand
# back). Otherwise (a kdall kernel): kd off, two learning passes at 16 48 60,
# kd on. One run per point; counters after each step in /root/macro/TAG.txt.
T=${1:?tag}
S=$(cd "$(dirname "$0")" && pwd); R=$S/..
W="${MACRO_WORKERS:-1 8 16 32 48 60}"
G="${MACRO_GROUPS:-filebench memcached pgbench dbench blogbench sysbench}"
export ALLOW="api torture mm lkp paper grid net" KD_ALLOW=/root/allow_macro.txt KD_STATE=/root/kds_macro.json
O=/root/macro; mkdir -p $O
AL=/root/host_fs/kdlock/bench/allow
for a in $ALLOW; do cat $AL/$a.txt; done > $KD_ALLOW
check() {
	local i
	for i in $(seq 150); do pgrep -f "[k]d_daemon.py" > /dev/null || break; sleep 2; done
	echo "$1 $(date +%T) | $([ -r /sys/kernel/debug/kdlock_stats ] && awk '$1~/^(delegated|handback|hb_frontier|hb_user|hb_miss|hb_region|done_in_region)$/{printf "%s %s ", $1, $2}' /sys/kernel/debug/kdlock_stats) | complaints $(dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU')" >> $O/$T.txt
}
pass() {	# MODE TAG WORKERS PROFILE_N
	NS="$3" PN=$4 DUR=10 bash $R/paper-apps-20261120-64cpu/cases.sh $1 $2 $G > $O/$2-cases.out 2>&1; check "$2 cases"
	WORKERS="$3" bash $R/appgrid-20261118-64cpu/app_grid.sh $1 $2 metis > $O/$2-metis.out 2>&1; check "$2 metis"
}
check "$T start $(uname -r)"
if [ "${MACRO_MODE:-kd}" = native ]; then
	pass native $T-native "$W" 60
	echo "MACRO_DONE $(date +%F_%T)" >> $O/$T.txt
	exit 0
fi
pass off $T-off "$W" 999
rm -f $KD_STATE
for i in 1 2; do pass on $T-learn$i "16 48 60" 999; done
pass on $T-on "$W" 999
echo "MACRO_DONE $(date +%F_%T)" >> $O/$T.txt
