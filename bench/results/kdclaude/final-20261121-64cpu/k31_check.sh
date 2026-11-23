#!/bin/bash
# Correctness checks on kdall31 (kdall_check.sh: locktorture, run_corr plain and delegated, test-ww_mutex, mm_stress).
rm -rf /root/kdb && mkdir /root/kdb
rsync -a --exclude="*.o" --exclude=".*" /root/host_fs/kdlock/bench /root/host_fs/kdlock/include /root/kdb/
make -C /lib/modules/$(uname -r)/build M=/root/kdb/bench modules > /root/kdb/make.log 2>&1 || echo "bench build failed"
sync; insmod /root/kdb/bench/kd_bench.ko
ERA=0 bash /root/host_fs/kdlock/bench/results/kdclaude/kdall-native-20261117-64cpu/kdall_check.sh k31
rmmod kd_bench
echo K31_CHECK_DONE
