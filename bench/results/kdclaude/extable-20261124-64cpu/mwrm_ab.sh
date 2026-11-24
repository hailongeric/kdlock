#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# mwrm_ab.sh TAG: FxMark MWRM in one boot: kd off, and delegation with the
# zero-padded loads in the copy (A, the default) or handed back (B:
# translator config zeropad_loads false, as on kdall37). A and B each learn
# first (three passes at 16 and 64 workers, own state file), then two rounds
# of off, A, B. Points go to /root/appgrid/runs.txt (tags TAG-off1, TAG-A1,
# TAG-B1, ...), the daemon logs to /root/appgrid/kdd-TAG-*.log.
# Since mw2 every delegated run starts from a kernel without images
# (drop(), bench/vm/kd_drop_sites.py): mw1 did not, and a daemon leaves its
# images published for the next one.
T=${1:?tag}
S=$(cd "$(dirname "$0")" && pwd); R=$S/..
. $R/final-20261121-64cpu/set.sh
W="${MW_WORKERS:-8 16 32 48 64}"
AL=/root/host_fs/kdlock/bench/allow
for a in api torture mm lkp paper grid; do cat $AL/$a.txt; done > /root/allow_mw.txt
echo '{"zeropad_loads": false}' > /root/kd_nozp.json
O=/root/mw; mkdir -p $O; rm -f /root/kds_mwA.json /root/kds_mwB.json
drop() {	# unpublish every site of this boot (bench/vm/kd_drop_sites.py): each run's own images only
	/root/kdvenv/bin/python /root/host_fs/kdlock/bench/vm/kd_drop_sites.py /root/appgrid/kdd-*.log \
		/root/plainprof/kdd-*.log /root/tr/kdd-*.log /root/kds_*.json >> $O/$T.drops 2>&1
}
run() {	# MODE TAG STATE DAEMON_ARGS WORKERS
	if [ $1 = on ]; then
		# From a kernel without images; a short pass lets this configuration
		# publish its sites before the measured one.
		drop
		FX_TYPES=MWRM FX_S=3 KD_ALLOW=/root/allow_mw.txt KD_STATE=$3 KD_DAEMON_ARGS="$4" WORKERS=60 \
			bash $R/appgrid-20261118-64cpu/app_grid.sh on $2-warm fxmark > $O/$2-warm.out 2>&1
	fi
	FX_TYPES=MWRM KD_ALLOW=/root/allow_mw.txt KD_STATE=$3 KD_DAEMON_ARGS="$4" WORKERS="$5" \
		bash $R/appgrid-20261118-64cpu/app_grid.sh $1 $2 fxmark > $O/$2.out 2>&1
	echo "$2 $(date +%T) | $(awk '$1~/^(delegated|handback|hb_frontier|hb_miss|img_fixup)$/{printf "%s %s ", $1, $2}' /sys/kernel/debug/kdlock_stats)| complaints $(dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall|WARNING: CPU')" >> $O/$T.txt
}
for i in 1 2 3; do
	run on $T-learnA$i /root/kds_mwA.json "" "16 64"
	run on $T-learnB$i /root/kds_mwB.json "--config /root/kd_nozp.json" "16 64"
done
for k in 1 2; do
	run off $T-off$k /root/kds_mwA.json "" "$W"
	run on $T-A$k /root/kds_mwA.json "" "$W"
	run on $T-B$k /root/kds_mwB.json "--config /root/kd_nozp.json" "$W"
done
echo "MW_DONE $(date +%F_%T)" >> $O/$T.txt
