#!/bin/bash
# setfreq.sh: fix every CPU of the AMD host at the highest non-boost P-state (run with sudo).
# acpi-cpufreq offers 2600000 2100000 1500000 kHz; 3.0 GHz exists only as boost, which is not fixable.
echo 0 > /sys/devices/system/cpu/cpufreq/boost
for c in /sys/devices/system/cpu/cpu[0-9]*/cpufreq; do
	echo performance > $c/scaling_governor
	echo 2600000 > $c/scaling_max_freq
	echo 2600000 > $c/scaling_min_freq
done
