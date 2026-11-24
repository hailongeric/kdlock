#!/bin/bash
# zp_check.sh TAG: the image exception table in use (kdall38 and later).
# spin_zp (kd_bench.c): every section hashes a name ending at the last byte
# of a vmalloc page, so full_name_hash()'s word load faults and is fixed up.
# Native first, then delegated with the daemon on the bench allow list:
# mismatches must stay 0, img_fixup must follow the delegated sections, and
# the image must report its zero-padded loads. spin_hb (fixup handed back)
# runs as before. Expects kd_bench.ko built in /root/kdb/bench.
# A spinlock delegates only while a waiter of another node is queued
# (kd_deleg_numa): 8 workers stay on node 0 (CPUs 0-31, no delegation),
# 48 and 64 span both nodes.
T=${1:?tag}; O=/root/zp-$T; rm -rf $O; mkdir -p $O
B=/root/host_fs/kdlock/bench
lsmod | grep -q kd_bench || insmod /root/kdb/bench/kd_bench.ko
dmesg | wc -l > $O/dmesg.start
cd $B
python3 run_nano.py --family spin_zp --backend native --workers 8 48 64 --ms 3000 > $O/native.jsonl 2>&1
(cd /root/host_fs/kdlock/jit || exit 1
 setsid nohup /root/kdvenv/bin/python -u kd_daemon.py --state "" \
	--allow $B/allow/kd_bench.txt -v > $O/kdd.log 2>&1 < /dev/null &
 echo $! > $O/kdd.pid)
sleep 5
python3 run_nano.py --family spin_zp --backend kd --workers 64 --ms 3000 --warmup-ms 8000 > $O/warm.jsonl 2>&1
python3 run_nano.py --family spin_zp --backend kd --workers 8 48 64 --ms 3000 --repeat 2 > $O/kd.jsonl 2>&1
python3 run_nano.py --family spin_hb --backend kd --workers 48 64 --ms 3000 > $O/hb.jsonl 2>&1
P=$(cat $O/kdd.pid); kill -INT $P
for i in $(seq 60); do kill -0 $P 2>/dev/null || break; sleep 1; done
rmmod kd_bench
dmesg | tail -n +$(( $(cat $O/dmesg.start) + 1 )) | grep -E "BUG:|WARNING:|Oops|general protection|blocked for more" > $O/complaints.txt
python3 - $O > $O/summary.txt <<'PY'
import json, sys, glob
O = sys.argv[1]
for name in ("native", "warm", "kd", "hb"):
    for line in open("%s/%s.jsonl" % (O, name)):
        try:
            r = json.loads(line)
        except ValueError:
            print(name, "not json:", line.strip()[:160]); continue
        d = r.get("kd_delta", {})
        print("%-6s %-7s %-6s w=%-2d Mops/s=%-7.3f ok=%s mismatches=%s deleg=%s hb=%s hb_frontier=%s img_fixup=%s sessions=%s" % (
            name, r["family"], r["backend"], r["workers"], r.get("mops", 0), r.get("ok"),
            r.get("torn_reads"), d.get("delegated"), d.get("handback"), d.get("hb_frontier"),
            d.get("img_fixup"), d.get("sessions")))
PY
grep -h "zero-padded" $O/kdd.log | sed 's/.*instructions/instructions/' | sort | uniq -c | head >> $O/summary.txt
echo "complaints: $(wc -l < $O/complaints.txt)" >> $O/summary.txt
echo ZP_DONE >> $O/summary.txt
