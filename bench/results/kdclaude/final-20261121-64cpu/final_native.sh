#!/bin/bash
# The native twin: two rounds.
S=$(cd "$(dirname "$0")" && pwd); mkdir -p /root/finalres
python3 /root/skey.py virt_spin_lock_key > /root/finalres/native-key.txt
for r in 1 2; do bash $S/round.sh native fr$r; done
echo "FINAL_NATIVE_DONE $(date +%F_%T)" >> /root/finalres/progress.txt
