#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# tcbuild.sh KERNEL_BUILD_DIR: build the original TCLock modules
# (tclock_backend: spin, mutex, rwlock, rwsem, TCLOCK_NUMA=1) into /root/tc
# ShflLock's AQM, RWAQM and RW-AQS (TCLOCK_SHFL=1, /root/tc/shfl; it needs the
# rwsem module's AQS slow path, so load it after that one),
# and kd_bench with the TCLock backend (KDB_TCLOCK=1) into /root/kdbt, against
# the running kernel's build directory (BUILD_AND_TEST.md 5a). Guest only.
set -e
K=${1:?kernel build dir, e.g. /mnt/kdlock-builds/kda/outnat3}
S=/root/host_fs/kdlock
for f in spin mutex rwlock rwsem shfl; do
	rm -rf /root/tc/$f; mkdir -p /root/tc/$f
	rsync -a --exclude="*.o" --exclude=".*" $S/tclock_backend/ /root/tc/$f/
	case $f in spin) o="";; mutex) o="TCLOCK_MUTEX=1";; rwlock) o="TCLOCK_RWLOCK=1";; rwsem) o="TCLOCK_RWSEM=1";;
	shfl) o="TCLOCK_SHFL=1 KBUILD_EXTRA_SYMBOLS=/root/tc/rwsem/Module.symvers";; esac
	make -C $K M=/root/tc/$f $o TCLOCK_NUMA=1 modules > /root/tc/$f.log 2>&1 ||
		{ echo "build $f failed"; grep -E "error" /root/tc/$f.log | head; exit 1; }
done
ls /root/tc/*/*.ko
rm -rf /root/kdbt && mkdir /root/kdbt && rsync -a --exclude="*.o" --exclude=".*" $S/bench $S/include /root/kdbt/
make -C $K M=/root/kdbt/bench KDB_TCLOCK=1 TCLOCK_DIR=$S/tclock_backend \
	KBUILD_EXTRA_SYMBOLS="/root/tc/spin/Module.symvers /root/tc/mutex/Module.symvers /root/tc/rwlock/Module.symvers /root/tc/rwsem/Module.symvers /root/tc/shfl/Module.symvers" \
	modules > /root/kdbt/make.log 2>&1 || { grep -E "error" /root/kdbt/make.log | head; exit 1; }
ls -la /root/kdbt/bench/kd_bench.ko
sync
