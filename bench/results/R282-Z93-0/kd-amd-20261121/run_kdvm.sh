#!/bin/bash
# Copy of the kdclaude VM on the AMD host R282-Z93-0 (10.176.26.38), adapted from
# 10.176.26.71:~/vm/qemu-scripts/run_claude_vm.sh. Its own disks, share, ports, monitor and log.
#
#   run_kdvm.sh            start (SSH: ssh -p 2223 root@127.0.0.1)
#   run_kdvm.sh monitor    attach to the QEMU monitor
#   run_kdvm.sh pin        pin vCPU threads to host CPUs (after every start)
#   run_kdvm.sh stop       ACPI power-off request
#
# Host: 2 x AMD EPYC 7K62 (48 cores per socket, SMT off), node 0 = CPUs 0-47, node 1 = 48-95.
# Guest: 96 vCPUs as 2 nodes x 48, vCPU i on host CPU i (one vCPU per physical core),
# 240 GiB per node bound to the matching host node.
set -euo pipefail

D=/home/eric/kdvm
DISKS=$D/disks
SHARE=$D/vm-shared
MONITOR=$D/qemu-monitor.sock
SERIAL=$D/qemu-serial.log
PIDFILE=$D/qemu.pid
NAME=kdamd
SSH_PORT=2223

HOST_N0=($(seq 0 47))
HOST_N1=($(seq 48 95))

case "${1:-start}" in
monitor) exec nc -U "$MONITOR" ;;
stop)    echo system_powerdown | nc -U -N "$MONITOR" >/dev/null; exit 0 ;;
pin)
  pid=$(cat "$PIDFILE")
  host=("${HOST_N0[@]}" "${HOST_N1[@]}")
  for t in /proc/$pid/task/*; do
    n=$(cat "$t/comm")
    case "$n" in
      "CPU "*"/KVM") i=${n#CPU }; i=${i%%/*}; taskset -pc "${host[$i]}" "${t##*/}" >/dev/null ;;
    esac
  done
  echo "pinned"; exit 0 ;;
start) ;;
*) echo "usage: $0 [start|monitor|pin|stop]" >&2; exit 2 ;;
esac

if [ -f "$PIDFILE" ] && kill -0 "$(cat "$PIDFILE")" 2>/dev/null; then
  echo "$NAME already running (pid $(cat "$PIDFILE"))" >&2; exit 1
fi
rm -f "$MONITOR"
[ -f "$SERIAL" ] && mv "$SERIAL" "$SERIAL.prev"

qemu-system-x86_64 \
  -name "$NAME,debug-threads=on" \
  -enable-kvm -cpu host \
  -smp 96,maxcpus=96,sockets=2,cores=48,threads=1 \
  -m 480G \
  -object memory-backend-ram,id=mem0,size=240G,host-nodes=0,policy=bind \
  -object memory-backend-ram,id=mem1,size=240G,host-nodes=1,policy=bind \
  -numa node,nodeid=0,cpus=0-47,memdev=mem0 \
  -numa node,nodeid=1,cpus=48-95,memdev=mem1 \
  -device virtio-scsi-pci,id=scsi0 \
  -drive "file=$DISKS/kdclaude-root.qcow2,format=qcow2,if=none,id=drive_system,discard=unmap" \
  -device scsi-hd,drive=drive_system,bus=scsi0.0,bootindex=0 \
  -drive "file=$DISKS/kdclaude-builds.qcow2,format=qcow2,if=none,id=drive_builds,discard=unmap" \
  -device scsi-hd,drive=drive_builds,bus=scsi0.0 \
  -netdev "user,id=n1,hostfwd=tcp:127.0.0.1:$SSH_PORT-:22" \
  -device virtio-net-pci,netdev=n1 \
  -virtfs "local,path=$SHARE,mount_tag=hostshare,security_model=none,id=hostshare" \
  -display none \
  -serial "file:$SERIAL" \
  -monitor "unix:$MONITOR,server=on,wait=off" \
  -pidfile "$PIDFILE" -daemonize
echo "started $NAME; pin vCPUs with: $0 pin"
