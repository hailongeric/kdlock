#!/bin/bash
# tunnel.sh: reverse tunnel from the AMD host to the cloud host (its sshd at the cloud host's 127.0.0.1:3335).
pgrep -u eric -f "[a]utossh.*3335" > /dev/null && exit 0
AUTOSSH_GATETIME=0 setsid nohup autossh -M 0 -N -o ServerAliveInterval=30 -o ServerAliveCountMax=4 \
	-o ExitOnForwardFailure=yes -R 127.0.0.1:3335:localhost:22 root@96.44.157.161 >> ~/kdtunnel.log 2>&1 < /dev/null &
