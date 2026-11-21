# The final round's cases and settings (sourced by round.sh).
export WORKERS="1 2 4 6 8 12 16 24 32 40 48 56 60 64"
export NS="$WORKERS" PN=999 DUR=6
export WIS_S=6 FX_S=10 WRK_D=8s
export LDB_VARIANTS=ivm FSDIR=tmpfs
# One allow list and one daemon state for every benchmark of the round.
export ALLOW="api torture mm lkp paper"
export KD_ALLOW=/root/allow_final.txt KD_STATE=/root/kds_final.json
export ONLY='^(pbe-(ctl|wait)|fio-randwrite-shared|vms-small-allocs|vms-mmap-pread-rand-mt|fsm1d-tmpfs|sng-(sockfd|fd-abuse|shm|netlink-task)|wis-(open2|fallocate1|unlink1)|ub-execl)$'
GROUPS_F="fsdir perfb fio vms vms2 unixbench wis wis2 sng sng2"
