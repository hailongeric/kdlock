#!/bin/bash
# one worker: time per operation with 0, 64, 256 rounds of work between operations
cd /root/host_fs/kdlock/bench
for f in spin mutex rwlock; do for po in 0 64 256; do for b in native; do
	r=$(python3 run_nano.py --family $f --backend $b --layout list --lines 8 --post $po --workers 1 --ms 2000 --warmup-ms 500 2>/dev/null | tail -1)
	echo "$f l08 post $po $b $(echo "$r" | python3 -c 'import json,sys; r=json.loads(sys.stdin.read()); print("%.2f Mops %.1f ns/op" % (r["mops"], 1e3 / r["mops"]))')"
done; done; done
for po in 0 64 256; do
	r=$(python3 run_nano.py --family spin --layout list --lines 2 --post $po --backend native --workers 1 --ms 2000 --warmup-ms 500 2>/dev/null | tail -1)
	echo "spin l02 post $po native $(echo "$r" | python3 -c 'import json,sys; r=json.loads(sys.stdin.read()); print("%.2f Mops %.1f ns/op" % (r["mops"], 1e3 / r["mops"]))')"
done
echo POST_DONE
