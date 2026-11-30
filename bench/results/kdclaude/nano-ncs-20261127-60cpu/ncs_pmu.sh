#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# ncs_pmu.sh TAG: cache lines moved per lock operation in the file-lock-list
# nano benchmark (ranges, K = 1024), as ../analysis-20261125-60cpu section 6
# counts them: one 12-s run per point, perf stat -a over 3 s in its middle
# (the window is checked against workers x 3 s of cycles). Every family,
# Native, kd, TCLock, ShflLock, at PMU_WORKERS (default 16 and 64). Needs
# the bench module loaded and, for kd, the daemon with images published.
# Lines in /root/ncs/TAG-pmu.txt (one block per point).
T=${1:?tag}
O=/root/ncs; cd /root/host_fs/kdlock/bench
EV=cycles,instructions,mem_load_l3_hit_retired.xsnp_fwd,mem_load_l3_hit_retired.xsnp_no_fwd,l2_rqsts.rfo_miss,mem_load_l3_miss_retired.remote_hitm,mem_load_l3_miss_retired.remote_fwd
for n in ${PMU_WORKERS:-16 64}; do
	for f in spin mutex rwlock rwsem; do
		for b in native kd tclock shfllock; do
			python3 run_nano.py --family $f --backend $b --layout ranges --post 1024 --workers $n \
				--ms 12000 --warmup-ms 1000 > $O/pmu-run.json 2>&1 & p=$!
			sleep 5
			perf stat -a -x, -e $EV -o $O/pmu-run.stat -- sleep 3
			wait $p
			python3 - $f $b $n >> $O/$T-pmu.txt <<'PY'
import json, sys
f, b, n = sys.argv[1], sys.argv[2], int(sys.argv[3])
r = json.loads(open("/root/ncs/pmu-run.json").read().strip().splitlines()[-1])
ops = r["mops"] * 3e6
ev = {}
for l in open("/root/ncs/pmu-run.stat"):
    x = l.strip().split(",")
    if len(x) > 4 and x[0] and x[0][0].isdigit():
        ev[x[2]] = float(x[0])
busy = ev.get("cycles", 0) / (n * 3 * 2.8e9)
po = lambda k: ev.get(k, 0) / ops if ops else 0
print(json.dumps({"family": f, "backend": b, "workers": n, "mops": r["mops"], "ok": r["ok"],
                  "delegated": r.get("kd_delta", {}).get("delegated", 0), "busy": round(busy, 2),
                  "ns_per_op": round(1e3 / r["mops"], 1) if r["mops"] else 0,
                  "load_same_socket": round(po("mem_load_l3_hit_retired.xsnp_fwd") + po("mem_load_l3_hit_retired.xsnp_no_fwd"), 2),
                  "load_other_socket": round(po("mem_load_l3_miss_retired.remote_hitm") + po("mem_load_l3_miss_retired.remote_fwd"), 2),
                  "rfo_miss": round(po("l2_rqsts.rfo_miss"), 2),
                  "instructions": round(po("instructions"), 0)}))
PY
		done
	done
done
echo "PMU_DONE $T $(date +%T)" >> $O/$T-pmu.txt
