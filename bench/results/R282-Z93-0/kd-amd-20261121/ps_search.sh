#!/bin/bash
# ps_search.sh TAG: the parameter search for Psearchy with large per-thread tables, in the
# guest on the native kernel. For each -m in PS_MS (default 1024 2048 3072) and each worker
# count in PS_NS (default 16 48 94; 3072 only up to 48 workers: 47 threads x about 4.5 GB
# would not fit into one guest node), app_grid.sh native TAG psearchy with PS_M set and no -l.
# Then, if PROF_M is set, one run at PROF_N workers and -m PROF_M under perf record -a -g and
# one under perf lock contention -a -b; report in /root/amd/ps-prof-TAG.txt.
TAG=${1:?tag}
O=/root/amd; mkdir -p $O
G=/root/host_fs/kdlock/bench/results/kdclaude/appgrid-20261118-64cpu/app_grid.sh
p() { echo "pssearch $TAG $(date +%T) $*" >> $O/progress.txt; }
export PS_L= PS_TO=${PS_TO:-2400}
p "start $(uname -r)"
# PS_COPIES=K: a corpus K times the source tree with the same number of files (ps_corpus.py),
# on a tmpfs at /root/psbig-K (kept between runs); the list goes to /root/pslist-K.txt.
if [ "${PS_COPIES:-1}" -gt 1 ]; then
	D=/root/psbig-$PS_COPIES L=/root/pslist-$PS_COPIES.txt
	if ! mountpoint -q $D; then
		mkdir -p $D && mount -t tmpfs -o size=$(( PS_COPIES * 3 ))G tmpfs $D
		python3 /root/host_fs/kdlock/bench/results/R282-Z93-0/kd-amd-20261121/ps_corpus.py $PS_COPIES $D $L
		p "corpus x$PS_COPIES: $(du -sh $D | cut -f1), $(wc -l < $L) files"
	fi
	export PS_FILES=$L PS_TEXT=$D
fi

for m in ${PS_MS:-1024 2048 3072}; do
	ns=""
	for n in ${PS_NS:-16 48 94}; do [ $m -gt 2048 ] && [ $n -gt 48 ] && continue; ns="$ns $n"; done
	PS_M=$m PS_VAR=m$m${PS_COPIES:+x$PS_COPIES} WORKERS="$ns" bash $G native $TAG psearchy > $O/ps-$TAG-m$m.out 2>&1
	p "done m$m:$ns"
done
if [ -n "${PROF_M:-}" ]; then
	A=/root/appbench; P=$A/ivm/psearchy; n=${PROF_N:-94}
	mkdir -p /tmp/db && mount -t tmpfs none /tmp/db
	for i in $(seq 0 $n); do mkdir /tmp/db/db$i; done
	perf record -a -g -o /root/ps-prof-$TAG.data -- taskset -c 0-$((n - 1)) $P/mkdb/pedsort -t /tmp/db/db -c $n \
		-m $PROF_M < ${PS_FILES:-$A/text-files.txt} > $O/ps-prof-$TAG.pedsort 2>&1
	rm -rf /tmp/db/db*; for i in $(seq 0 $n); do mkdir /tmp/db/db$i; done
	perf lock contention -a -b -E 15 -- taskset -c 0-$((n - 1)) $P/mkdb/pedsort -t /tmp/db/db -c $n \
		-m $PROF_M < ${PS_FILES:-$A/text-files.txt} > $O/ps-lock-$TAG.txt 2>&1
	umount /tmp/db; rmdir /tmp/db
	{ echo "== pedsort -c $n -m $PROF_M"; tail -3 $O/ps-prof-$TAG.pedsort
	  echo "== by object"; perf report -i /root/ps-prof-$TAG.data --no-children --sort dso --stdio 2>/dev/null | grep -E "^ +[0-9]" | head -6
	  echo "== self, top 40"; perf report -i /root/ps-prof-$TAG.data --no-children --sort sym --stdio 2>/dev/null | grep -v "^#" | grep -E "^ +[0-9]" | head -40
	  echo "== kernel, top 30"; perf report -i /root/ps-prof-$TAG.data --no-children --sort sym --stdio 2>/dev/null | grep -E "^ +[0-9].*\[k\]" | head -30
	  echo "== perf lock contention"; cat $O/ps-lock-$TAG.txt
	  echo "== callers of the lock slow paths"
	  perf report -i /root/ps-prof-$TAG.data --no-children --sort sym --stdio -G \
		--symbols=osq_lock,rwsem_down_write_slowpath,rwsem_down_read_slowpath,native_queued_spin_lock_slowpath,queued_spin_lock_slowpath,rwsem_optimistic_spin 2>/dev/null | grep -v "^#" | head -150
	} > $O/ps-prof-$TAG.txt 2>&1
	p "profile done"
fi
p "PS_SEARCH_DONE"
