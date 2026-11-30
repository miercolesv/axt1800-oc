#!/bin/sh
# Test harness: a fake cpufreq sysfs tree plus a loop that plays the kernel.
# Usage: fake-sysfs.sh DIR  (creates DIR, runs the kernel loop until DIR/stop exists)
set -eu
d=$1
c=$d/sys/devices/system/cpu/cpufreq
p=$c/policy0
mkdir -p "$p" "$d/sys/class/thermal/thermal_zone0" "$d/sysinfo"
echo glinet,gl-axt1800 >"$d/sysinfo/board_name"
echo 0 >"$c/boost"
# Like a kernel that has had boost on once: cpuinfo_max_freq stays at the top step.
echo "1560000" >"$p/cpuinfo_max_freq"
echo "864000 1056000 1200000 " >"$p/scaling_available_frequencies"
echo "1272000 1344000 1416000 1488000 1560000 " >"$p/scaling_boost_frequencies"
echo "performance schedutil " >"$p/scaling_available_governors"
echo schedutil >"$p/scaling_governor"
echo 1200000 >"$p/scaling_max_freq"
echo 864000 >"$p/cpuinfo_cur_freq"
echo cpu-thermal >"$d/sys/class/thermal/thermal_zone0/type"
echo 61000 >"$d/sys/class/thermal/thermal_zone0/temp"
echo >"$d/events"
# Writes like sysfs: a reader never sees a half-written file.
put() { echo "$1" >"$2.tmp" && mv "$2.tmp" "$2"; }
lastboost=0
while [ ! -e "$d/stop" ]; do
	boost=$(cat "$c/boost")
	if [ "$boost" != "$lastboost" ]; then
		# The kernel lowers the limit to the stock ceiling when boost goes off.
		[ "$boost" = 1 ] || put 1200000 "$p/scaling_max_freq"
		echo "boost=$boost gov=$(cat "$p/scaling_governor")" >>"$d/events"
		lastboost=$boost
	fi
	if [ "$(cat "$p/scaling_governor")" = performance ]; then
		put "$(cat "$p/scaling_max_freq")" "$p/cpuinfo_cur_freq"
		[ "$(cat "$p/cpuinfo_cur_freq")" = 1560000 ] && echo "TOP CLOCK REACHED" >>"$d/events"
	else
		put 864000 "$p/cpuinfo_cur_freq"
	fi
	sleep 0.05
done
