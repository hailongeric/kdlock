#!/bin/bash
# one long run, counters in the middle: validity check
B=$1; N=$2; F=${3:-spin}; L=${4:-8}; PO=${5:-64}
cd /root/host_fs/kdlock/bench
python3 run_nano.py --family $F --backend $B --layout list --lines $L --post $PO --workers $N --ms 12000 --warmup-ms 1000 > /root/pt.json 2>&1 & p=$!
sleep 5
perf stat -a -x, -e cycles,instructions,mem_load_l3_hit_retired.xsnp_fwd,mem_load_l3_hit_retired.xsnp_no_fwd,l2_rqsts.rfo_miss,l2_rqsts.demand_data_rd_miss,l2_rqsts.all_rfo,mem_load_l3_miss_retired.remote_hitm,mem_load_l3_miss_retired.remote_fwd,ocr.demand_rfo.l3_miss -o /root/pt.stat -- sleep 3
wait $p
python3 - <<'PY'
import json
r = json.loads(open("/root/pt.json").read().strip().splitlines()[-1])
ops = r["mops"] * 3e6
print("mops %.2f ok %s deleg %s" % (r["mops"], r["ok"], r.get("kd_delta", {}).get("delegated")))
for l in open("/root/pt.stat"):
    f = l.strip().split(",")
    if len(f) > 4 and f[0] and f[0][0].isdigit():
        print("%-40s %14.0f  per op %8.3f  running %s%%" % (f[2], float(f[0]), float(f[0]) / ops, f[4]))
PY
