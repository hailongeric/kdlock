# Second pass (sourced by run_kd2.sh): the cases with lock contention on native in the first pass.
export ONLY='^(fsm1d-(tmpfs|ext4|xfs)|apache-keepalive|pbe-(ctl|wait)|fio-randwrite-shared|vms-small-allocs|vms-mmap-pread-rand-mt|vms-lru-file-mmap-read-rand|ub-execl|wis-(fallocate1|open2|unlink1)|sng-(shm|fd-abuse|sockfd|netlink-task|dirmany|memfd))$'
GROUPS_P="fsdir apache perfb fio vms vms2 unixbench wis wis2 sng sng2"
