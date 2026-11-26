#!/bin/bash
# clattr.sh BACKEND N LINES [FAMILY POST TAG]: one 12-s nano run; at 5 s, 3 s of
# perf record -a sampling cycles (period 1e6), loads served by another core
# (xsnp_fwd + xsnp_no_fwd, period 2000) and L2 RFO misses (period 2000); IPs
# mapped through /proc/kallsyms (module symbols included; addresses outside
# every symbol: "[image]", kd's copies). Per-operation counts per function.
B=$1; N=$2; L=$3; F=${4:-spin}; PO=${5:-64}; T=${6:-x}
O=/root/clattr; mkdir -p $O
cd /root/host_fs/kdlock/bench
python3 run_nano.py --family $F --backend $B --layout list --lines $L --post $PO --workers $N --ms 12000 --warmup-ms 1000 > $O/run.json 2>&1 & p=$!
sleep 5
perf record -a -o $O/p.data -e cycles -c 1000000 -e mem_load_l3_hit_retired.xsnp_fwd -c 2000 \
	-e mem_load_l3_hit_retired.xsnp_no_fwd -c 2000 -e l2_rqsts.rfo_miss -c 2000 -- sleep 3 > /dev/null 2>&1
wait $p
perf script -i $O/p.data -F event,ip 2>/dev/null > $O/p.txt
cp /proc/kallsyms $O/kallsyms
python3 - $O/run.json $O/p.txt $O/kallsyms $B $N $L $F $T <<'PY'
import bisect, collections, json, sys
r = json.loads(open(sys.argv[1]).read().strip().splitlines()[-1])
ops = r["mops"] * 3e6
syms = []
for l in open(sys.argv[3]):
    p = l.split()
    if len(p) >= 3 and p[1] in "tTwW":
        syms.append((int(p[0], 16), p[2] + (" " + p[3] if len(p) > 3 else "")))
syms.sort(); keys = [a for a, _ in syms]
def sym(a):
    i = bisect.bisect_right(keys, a) - 1
    if i < 0 or a - syms[i][0] > 0x4000:
        return "[image]" if a >= 0xffffffffc0000000 else "[?]"
    return syms[i][1]
per = {"cycles": 1e6, "mem_load_l3_hit_retired.xsnp_fwd": 2000, "mem_load_l3_hit_retired.xsnp_no_fwd": 2000, "l2_rqsts.rfo_miss": 2000}
c = collections.defaultdict(collections.Counter)
for l in open(sys.argv[2]):
    p = l.split()
    if len(p) < 2: continue
    ev = p[0].rstrip(":")
    try: ip = int(p[1], 16)
    except ValueError: continue
    k = "loads" if "xsnp" in ev else ("rfo" if "rfo" in ev else "cycles")
    c[k][sym(ip)] += per.get(ev, 0)
d = r.get("kd_delta", {})
print("## %s %s workers=%s lines=%s mops=%.3f ok=%s delegated/op=%.2f sessions=%s" % (sys.argv[8], sys.argv[4], sys.argv[5], sys.argv[6], r["mops"], r["ok"],
      d.get("delegated", 0) / max(r.get("writes", 1), 1) if d else 0, d.get("sessions", "-")))
for k, unit in (("cycles", "ns/op"), ("loads", "loads/op"), ("rfo", "rfo/op")):
    tot = sum(c[k].values())
    scale = (1 / 2.8) if k == "cycles" else 1
    print("%s total %.2f %s" % (k, tot / ops * scale, unit))
    for s, v in c[k].most_common(12):
        print("   %8.3f  %5.1f%%  %s" % (v / ops * scale, 100 * v / tot if tot else 0, s))
PY
