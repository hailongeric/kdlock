#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# ua_ab.sh TAG: user accesses in the copy (kdall40), in one boot, host A at
# 2.8 GHz: the shared futex word (wait, mutex), the shared UDP socket,
# Apache and LevelDB at 8 16 32 48 60 workers, kd off, then delegation with
# user accesses in the copy (A, translator default) and without (B: config
# user_access false, stac a frontier as up to kdall39). A and B each learn
# three passes at 16 48 60 with their own state file, then off, A, B.
# Points: /root/appgrid/runs.txt and /root/plainprof/ivm-runs.txt (tags
# TAG-off, TAG-A, TAG-B); counters after each step: /root/ua/TAG.txt.
# Every delegated run starts from a kernel without images (drop(): a
# daemon leaves its images published, and the next one would run the
# other configuration's images for every site it does not publish itself;
# ua1 did, see README).
T=${1:?tag}
S=$(cd "$(dirname "$0")" && pwd); R=$S/..
. $R/final-20261121-64cpu/set.sh
W="${UA_WORKERS:-8 16 32 48 60}"
AL=/root/host_fs/kdlock/bench/allow
for a in api torture mm lkp paper grid net; do cat $AL/$a.txt; done > /root/allow_ua.txt
echo '{"user_access": false}' > /root/kd_nouser.json
O=/root/ua; mkdir -p $O; rm -f /root/kds_uaA.json /root/kds_uaB.json
export LDB_VARIANTS=ivm UDP_S=8 FUTEX_S=8
check() {
	local i
	for i in $(seq 150); do pgrep -f "[k]d_daemon.py" > /dev/null || break; sleep 2; done
	echo "$1 $(date +%T) | $(python3 /root/host_fs/kdlock/bench/vm/pcpu.py obj_stock memcg_stock 2>&1 | sed -E 's/: acquired set on ([0-9]+) of [0-9]+ CPUs:/ \1/' | tr '\n' ' ')| $(awk '$1~/^(delegated|handback|hb_frontier|hb_user|hb_pinned|hb_miss|hb_region|done_in_region|img_fixup)$/{printf "%s %s ", $1, $2}' /sys/kernel/debug/kdlock_stats) | complaints $(dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU')" >> $O/$T.txt
}
drop() {	# unpublish every site of this boot (bench/vm/kd_drop_sites.py): each run's own images only
	/root/kdvenv/bin/python /root/host_fs/kdlock/bench/vm/kd_drop_sites.py /root/appgrid/kdd-*.log \
		/root/plainprof/kdd-*.log /root/tr/kdd-*.log /root/kds_*.json >> $O/$T.drops 2>&1
}
run() {	# MODE TAG STATE DAEMON_ARGS WORKERS
	if [ $1 = on ]; then
		# From a kernel without images; a short pass at 60 workers lets this
		# configuration's daemon publish its sites (2-6 s each) before the
		# measured pass, whose own daemon then finds them in place.
		drop
		KD_ALLOW=/root/allow_ua.txt KD_STATE=$3 KD_DAEMON_ARGS="$4" WORKERS=60 FUTEX_S=3 \
			FUTEX_MODES=wait UDP_S=3 WRK_D=3s \
			bash $R/appgrid-20261118-64cpu/app_grid.sh on $2-warm futex udp apache > $O/$2-warm.out 2>&1
	fi
	KD_ALLOW=/root/allow_ua.txt KD_STATE=$3 KD_DAEMON_ARGS="$4" WORKERS="$5" \
		bash $R/appgrid-20261118-64cpu/app_grid.sh $1 $2 futex udp apache > $O/$2-grid.out 2>&1
	check "$2 grid"
	KD_ALLOW=/root/allow_ua.txt KD_STATE=$3 KD_DAEMON_ARGS="$4" WORKERS="$5" \
		bash $R/plain-20261119-64cpu/ivm_apps.sh $1 $2 leveldb > $O/$2-ldb.out 2>&1
	check "$2 leveldb"
}
check "$T start $(uname -r)"
run off $T-off /root/kds_uaA.json "" "$W"
for i in 1 2 3; do
	run on $T-learnA$i /root/kds_uaA.json "" "16 48 60"
	run on $T-learnB$i /root/kds_uaB.json "--config /root/kd_nouser.json" "16 48 60"
done
run on $T-A /root/kds_uaA.json "" "$W"
run on $T-B /root/kds_uaB.json "--config /root/kd_nouser.json" "$W"
echo "UA_DONE $(date +%F_%T)" >> $O/$T.txt
