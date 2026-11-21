# The cases of this round (sourced by run_native.sh and run_kd.sh).
export ONLY='^(fsm1d-(tmpfs|ext4|xfs)|apache-(keepalive|close)|netperf-TCP_CRR|memcached|pbe-(ctl|wait)|fio-randwrite-shared|vms-small-allocs|vms-mmap-pread-rand-mt|vms-lru-file-mmap-read-rand|dbench-ext4|filebench-(webserver|varmail)|ub-execl|wis-(fallocate1|open2|unlink1)|sng-(shm|fd-abuse|sockfd|netlink-task|udp|sockdiag|dirmany|rename|memfd))$'
GROUPS_P="fsdir apache netx perfb fio vms vms2 fsx filebench unixbench wis wis2 sng sng2"
