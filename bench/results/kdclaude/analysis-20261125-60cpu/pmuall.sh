#!/bin/bash
# daemon for the bench module, warm-up, then pmutest for kd/native/tclock at 1, 16, 60 workers, lists of 2 and 8
S=/root/host_fs/kdlock
(cd $S/jit || exit 1; setsid nohup /root/kdvenv/bin/python -u kd_daemon.py --state "" \
	--allow $S/bench/allow/kd_bench.txt -v > /root/pmuall-kdd.log 2>&1 < /dev/null & echo $! > /root/pmuall.pid)
sleep 5
cd $S/bench
for l in 2 8; do python3 run_nano.py --family spin --backend kd --layout list --lines $l --workers 32 --ms 2000 --warmup-ms 8000 > /dev/null 2>&1; done
for n in 1 16 60; do for b in native kd tclock; do for l in 2 8; do
	echo "== $b l$l $n"; bash /root/pmutest.sh $b $n spin $l 64
done; done; done
kill -INT $(cat /root/pmuall.pid)
for i in $(seq 60); do pgrep -f "^/root/kdvenv/bin/python -u kd_daemon.py" > /dev/null || break; sleep 1; done
echo PMUALL_DONE
