#!/bin/bash
# Cloud-host driver of the final round: native twin (two rounds), then the kd kernel (off x2, learning, on x2).
G=aa0bde06-47f6-4049-aaaf-13d052e53961
F=/root/host_fs/kdlock/bench/results/kdclaude/final-20261121-64cpu
r() { until timeout 40 ssh -o BatchMode=yes -o ConnectTimeout=10 kd-vm "$1" 2>/dev/null; do sleep 30; done; }
boot() {
	r "uname -r | grep -q $1 || { grub-reboot 'gnulinux-advanced-$G>gnulinux-7.0.0-38-$1-advanced-$G' && sync && (setsid sh -c 'sleep 1; reboot' > /dev/null 2>&1 &); }; true"
	sleep 30
	r "uname -r | grep -q $1"
	sleep 30
}
r "mkdir -p /root/finalres; true"
r "grep -q BUILD27_START /root/finalres/progress.txt 2>/dev/null || { echo BUILD27_START >> /root/finalres/progress.txt; rm -f /root/build2.done; cd /root; (setsid nohup bash /root/build2.sh > /dev/null 2>&1 < /dev/null &); }; true"
r "test -f /root/build2.done"
r "cat /root/buildk-kdall27.out | grep -v copied | tr '\n' ' '; true"
echo BUILD_DONE
boot kdnat21
r "grep -q FN2_START /root/finalres/progress.txt 2>/dev/null || { echo FN2_START >> /root/finalres/progress.txt; cd /root; (setsid nohup bash $F/final_native.sh > /root/finalres/native.out 2>&1 < /dev/null &); }; true"
echo NATIVE_STARTED
r "grep -q FINAL_NATIVE_DONE /root/finalres/progress.txt"
echo NATIVE_DONE
boot kdall27
r "grep -q FK_START /root/finalres/progress.txt || { echo FK_START >> /root/finalres/progress.txt; cd /root; (setsid nohup bash $F/final_kd.sh > /root/finalres/kd.out 2>&1 < /dev/null &); }; true"
echo KD_STARTED
r "grep -q FINAL_KD_DONE /root/finalres/progress.txt"
echo CHAINF_DONE
