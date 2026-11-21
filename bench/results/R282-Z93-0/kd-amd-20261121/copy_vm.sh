#!/bin/bash
# copy_vm.sh DISK...: run on 10.176.26.71 (A) as eric while the kdclaude guest is powered off.
# Copies the current state (active layer, no internal snapshots) of each named disk of
# ~/vm/qemu-disks to the AMD host's ~/kdvm/disks over the internal LAN: qemu-nbd on the AMD
# host serves a fresh qcow2 of the same virtual size on its 127.0.0.1:10809, reached through
# an ssh forward from A; qemu-img convert reads the source read-only and writes only
# allocated, non-zero data. The source images are opened read-only and not changed.
# Then the small shared directories the guest uses besides kdlock (appbench, lkpbench,
# kdlock-lkp, local_tmp) go to the AMD host's ~/kdvm/vm-shared. Log: ~/kdvm-copy.log
set -u
AMD=eric@10.176.26.38
SRC=/home/eric/vm/qemu-disks
log() { echo "$(date +%T) $*"; }
for d in "$@"; do
	f=$SRC/$d.qcow2
	sz=$(qemu-img info --output=json "$f" | python3 -c 'import json,sys; print(json.load(sys.stdin)["virtual-size"])')
	log "$d: virtual size $sz"
	ssh $AMD "test ! -e ~/kdvm/disks/$d.qcow2 && qemu-img create -q -f qcow2 ~/kdvm/disks/$d.qcow2 $sz &&
		qemu-nbd --fork -f qcow2 --cache=writeback -b 127.0.0.1 -p 10809 -x d --discard=unmap --detect-zeroes=unmap ~/kdvm/disks/$d.qcow2 > /dev/null 2>&1" < /dev/null ||
		{ log "$d: target setup failed"; exit 1; }
	ssh -f -N -o ExitOnForwardFailure=yes -L 127.0.0.1:10809:127.0.0.1:10809 $AMD < /dev/null > /dev/null 2>&1 ||
		{ log "$d: forward failed"; exit 1; }
	t0=$(date +%s)
	qemu-img convert -n --target-is-zero -W -m 16 -f qcow2 -O raw "$f" nbd://127.0.0.1:10809/d
	rc=$?
	log "$d: convert exit $rc in $(( $(date +%s) - t0 )) s"
	pkill -u eric -f "[s]sh -f -N -o ExitOnForwardFailure=yes -L 127.0.0.1:10809"
	ssh $AMD 'pkill -u eric -f "[q]emu-nbd --fork"; sleep 5; sync; pgrep -af "[q]emu-nbd"; true' < /dev/null
	[ $rc = 0 ] || exit 1
done
for s in appbench lkpbench kdlock-lkp local_tmp; do
	rsync -a /home/eric/vm/vm-shared/$s $AMD:kdvm/vm-shared/ && log "share $s copied"
done
log COPY_DONE
