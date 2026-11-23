#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# stat_diff.sh: every kdlock_stats counter over one 64-worker run of mmap1,
# mmap2, brk1, lock1, FxMark MWRM and MRDM with the daemon (state of
# analysis.sh), for the stop reasons, mode switches and sleeps behind the
# sections per session (/root/da/statdiff.txt).
R=$(cd "$(dirname "$0")" && pwd)/..
. $R/final-20261121-64cpu/set.sh
export WORKERS=64 KD_ALLOW=/root/allow_da.txt KD_STATE=/root/kds_da.json
O=/root/da; S=/sys/kernel/debug/kdlock_stats
one() {	# one NAME ARGS...: app_grid.sh on with ARGS, counters before and after
	local n=$1; shift
	grep -v "^#" $S > $O/sd0; "$@" > $O/sd-$n.out 2>&1; grep -v "^#" $S > $O/sd1
	echo "== $n $(grep -E "^sd-" $O/sd-$n.out | head -1)"
	paste $O/sd0 $O/sd1 | awk '{d=$4-$2; if (d) printf "%s %d\n", $1, d}' | tr '\n' ' '; echo
}
for t in mmap1 mmap2 brk1 lock1; do
	WIS_TESTS=$t one $t bash $R/appgrid-20261118-64cpu/app_grid.sh on sd-$t wis
done
for t in MWRM MRDM; do
	FX_TYPES=$t one $t bash $R/appgrid-20261118-64cpu/app_grid.sh on sd-$t fxmark
done
