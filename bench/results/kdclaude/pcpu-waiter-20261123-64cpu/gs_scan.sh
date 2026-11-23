#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# gs_scan.sh: which per-CPU data the images of the measured sites touch
# (master's %gs handling). Two learning passes of quick.sh's cases with
# kd_daemon.py --gs-report; then jit/gs_summary.py over the report.
R=$(cd "$(dirname "$0")" && pwd)
rm -f /root/gs_report.jsonl
export KD_DAEMON_ARGS="--gs-report /root/gs_report.jsonl"
QK_LEARN=2 QK_PARAM=kd_deleg_streak QK_VALUES=3 bash $R/quick.sh gs1
cd /root/host_fs/kdlock/jit && /root/kdvenv/bin/python gs_summary.py /root/gs_report.jsonl --all > /root/gs_summary.txt 2>&1
echo GS_DONE >> /root/qk/gs1.txt
