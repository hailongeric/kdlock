#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0
set -eu
if (( $# < 2 || $# > 4 )); then
    echo "usage: $0 NEW_OUTPUT_DIR plain|guarded [WORKERS [ITERATIONS_PER_WORKER]]" >&2
    exit 2
fi
out=$1
mode=$2
workers=${3:-60}
iterations=${4:-20000}
stats=/sys/kernel/debug/kdlock_stats
test -r "$stats"
case $mode in
    guarded) : "${DAEMON_LOG:?path to the active unbuffered verbose daemon log}"
             test -r "$DAEMON_LOG" ;;
    plain) ;;
    *) echo "choose plain or guarded" >&2; exit 2 ;;
esac
# Check the operator-selected mode against the kernel.
expected=0
if [[ $mode == guarded ]]; then expected=1; fi
awk -v expected="$expected" '$1 == "delegation" { seen=1; ok=($2==expected) }
    END { exit !(seen && ok) }' "$stats" || { echo "wrong delegation mode" >&2; exit 1; }

mkdir -- "$out"
here=$(cd -- "$(dirname -- "$0")" && pwd)
pcpu="$here/../../../vm/pcpu.py"
cc -std=gnu11 -O2 -Wall -Wextra -Werror -pthread "$here/futex_control.c" -o "$out/futex_control"
uname -a > "$out/kernel"
cat /proc/sys/kernel/random/boot_id > "$out/boot-id"
taskset -pc $$ > "$out/affinity"
sha256sum "$here/futex_control.c" "$out/futex_control" > "$out/checksums"
index=0
for arm in threads processes processes threads; do
    index=$((index+1))
    stem="$out/$index-$arm"
    if [[ $mode == guarded ]]; then
        log_start=$(stat -c '%s' "$DAEMON_LOG")
        python3 "$pcpu" obj_stock memcg_stock > "$stem.lockbytes-before"
    fi
    cat "$stats" > "$stem.before"
    status=0
    timeout 130 "$out/futex_control" "$arm" "$workers" "$iterations" > "$stem.out" 2>&1 || status=$?
    cat "$stats" > "$stem.after"
    if [[ $mode == guarded ]]; then
        sleep 1
        tail -c "+$((log_start+1))" "$DAEMON_LOG" > "$stem.events"
        python3 "$pcpu" obj_stock memcg_stock > "$stem.lockbytes-after"
    fi
    awk 'NR==FNR {before[$1]=$2; next}
        $1 ~ /^(delegated|handback|hb_user|hb_frontier|hb_miss|hb_region|done_in_region)$/ {
            print $1, $2-before[$1] }' "$stem.before" "$stem.after" > "$stem.deltas"
    cat "$stem.out"
    if (( status )); then echo "failed with status $status: $arm" >&2; exit "$status"; fi
done
