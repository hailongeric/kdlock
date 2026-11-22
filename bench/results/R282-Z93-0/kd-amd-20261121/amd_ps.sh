#!/bin/bash
# amd_ps.sh native|kd: Psearchy with large per-thread tables (README section 9), in the guest,
# in one boot. Configuration from the search (ps_search.sh): pedsort threads, -m 2048 (PS_M),
# no -l, corpus 8 times the source tree in 93283 files on tmpfs (PS_COPIES, ps_corpus.py),
# index on tmpfs, taskset 0..N-1, workers 1 16 32 48 64 80 94.
#   native  on kdnat21: warm-up (48 and 94 workers, discarded), pass p1 (all counts), pass p2
#           (without 1 worker: one 1-worker run takes about 35 minutes)
#   kd      on kdall26: warm-up, off o1 / o2 as above, learning passes with the daemon at 16, 48,
#           94 workers until hb_miss grows by fewer than 50 in a pass (at most 4), on n1 / n2.
#           Allow list: api torture mm lkp paper concatenated; state /root/kds_amd.json (kept).
# After every pass: per-CPU lock bytes and counters (/root/amd/ps-pcpu-passes.txt); app_grid.sh
# also records them after the benchmark (/root/appgrid/pcpu.txt). Tags start with "ps".
PH=${1:?phase}
O=/root/amd; mkdir -p $O
G=/root/host_fs/kdlock/bench/results/kdclaude/appgrid-20261118-64cpu/app_grid.sh
R=/root/host_fs/kdlock/bench/results/R282-Z93-0/kd-amd-20261121
AL=/root/host_fs/kdlock/bench/allow
K=${PS_COPIES:-8}
export PS_M=${PS_M:-2048} PS_L= PS_TO=${PS_TO:-3600} PS_VAR=m${PS_M:-2048}x$K
export KD_STATE=/root/kds_amd.json
ulimit -c 0
p() { echo "ps-$PH $(date +%T) $*" >> $O/progress.txt; }
rec() {
	{ echo "== $1 $(date +%T)"; python3 /root/host_fs/kdlock/bench/vm/pcpu.py obj_stock memcg_stock 2>&1
	  grep -E "^(delegated|handback|hb_miss|hb_region|done_in_region) " /sys/kernel/debug/kdlock_stats 2>/dev/null
	  echo "complaints $(dmesg | grep -ciE 'BUG:|lockup|hung_task|blocked for more|rcu.*stall')"; } >> $O/ps-pcpu-passes.txt
}
hbmiss() { awk '$1 == "hb_miss" {print $2}' /sys/kernel/debug/kdlock_stats; }
p "start $(uname -r)"
D=/root/psbig-$K L=/root/pslist-$K.txt
if ! mountpoint -q $D; then
	mkdir -p $D && mount -t tmpfs -o size=$(( K * 3 ))G tmpfs $D
	python3 $R/ps_corpus.py $K $D $L
fi
export PS_FILES=$L PS_TEXT=$D
p "corpus x$K: $(du -sh $D | cut -f1), $(wc -l < $L) files"
M=native; [ $PH = kd ] && M=off
WORKERS="48 94" bash $G $M psw-$PH psearchy > $O/psw-$PH.out 2>&1; rec psw-$PH; p "warm-up done"
if [ $PH = native ]; then
	WORKERS="1 16 32 48 64 80 94" bash $G native psp1 psearchy > $O/psp1.out 2>&1; rec psp1; p "done psp1"
	WORKERS="16 32 48 64 80 94" bash $G native psp2 psearchy > $O/psp2.out 2>&1; rec psp2; p "done psp2"
else
	cat $AL/api.txt $AL/torture.txt $AL/mm.txt $AL/lkp.txt $AL/paper.txt > /root/allow_ps.txt
	export KD_ALLOW=/root/allow_ps.txt
	WORKERS="1 16 32 48 64 80 94" bash $G off pso1 psearchy > $O/pso1.out 2>&1; rec pso1; p "done pso1"
	WORKERS="16 32 48 64 80 94" bash $G off pso2 psearchy > $O/pso2.out 2>&1; rec pso2; p "done pso2"
	for i in 1 2 3 4; do
		h0=$(hbmiss)
		WORKERS="16 48 94" bash $G on pslearn$i psearchy > $O/pslearn$i.out 2>&1; rec pslearn$i
		d=$(( $(hbmiss) - h0 )); p "done pslearn$i: hb_miss +$d"
		[ $i -ge 2 ] && [ $d -lt 50 ] && break
	done
	WORKERS="1 16 32 48 64 80 94" bash $G on psn1 psearchy > $O/psn1.out 2>&1; rec psn1; p "done psn1"
	WORKERS="16 32 48 64 80 94" bash $G on psn2 psearchy > $O/psn2.out 2>&1; rec psn2; p "done psn2"
	cat /sys/kernel/debug/kdlock_stats > $O/ps-kdlock_stats-final.txt
fi
sync
p "AMD_PS_DONE"
