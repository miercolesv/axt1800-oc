#!/bin/sh
# Runs boost-ladder.sh under busybox ash against the fake sysfs in fake-sysfs.sh.
# Cases: the speed-up check, a bad STEPS value, a wrong hash on one core, an
# interrupted run and a dropped connection. Every case must leave boost off.
set -u
here=$(cd "$(dirname "$0")" && pwd)
ladder=$here/../boost-ladder.sh
fails=0

start() { d=$(mktemp -d); busybox sh "$here/fake-sysfs.sh" "$d" & kpid=$!; sleep 0.3; }
stop() {
	boost=$(cat "$d/sys/devices/system/cpu/cpufreq/boost")
	touch "$d/stop"; wait "$kpid"
	if [ "$boost" = 0 ]; then echo "  ok: boost off afterwards"; else echo "  FAIL: boost left on"; fails=$((fails + 1)); fi
}
expect() {
	if grep -q "$1" "$d/log"; then echo "  ok: $1"; return; fi
	echo "  FAIL: no '$1' in output:"; sed 's/^/    /' "$d/log"; fails=$((fails + 1))
}
ladder_env() { env SYS="$d/sys" SYSINFO="$d/sysinfo" MIB=4 PASSES=2 ROUNDS=2 "$@"; }

echo "full ladder"; start
# Each hash takes a fixed 0.5 s whatever the fake clock, so the speed-up stays
# near x1.0 and a higher step must fail the check against the clock ratio.
mkdir -p "$d/bin"
printf '#!/bin/sh\nsleep 0.5\nexec busybox sha256sum "$@"\n' >"$d/bin/sha256sum"
chmod +x "$d/bin/sha256sum"
ladder_env PATH="$d/bin:$PATH" busybox sh "$ladder" >"$d/log" 2>&1
expect "speed-up is below 98% of the clock ratio"; stop

echo "bad STEPS"; start
ladder_env STEPS=1500000 busybox sh "$ladder" >"$d/log" 2>&1
expect "is not a boost step"; stop

echo "wrong hash on one core"; start
mkdir -p "$d/bin"
cat >"$d/bin/sha256sum" <<'EOS'
#!/bin/sh
out=$(busybox sha256sum "$@")
if [ "$(cat "$FAKE_CUR")" -gt 1200000 ]; then echo "$out" | sed '1s/^./x/'; else echo "$out"; fi
EOS
chmod +x "$d/bin/sha256sum"
ladder_env PATH="$d/bin:$PATH" FAKE_CUR="$d/sys/devices/system/cpu/cpufreq/policy0/cpuinfo_cur_freq" \
	busybox sh "$ladder" >"$d/log" 2>&1
expect "computed a wrong hash"; stop

echo "interrupted"; start
# Not through ladder_env: a backgrounded function gets a subshell's PID.
env SYS="$d/sys" SYSINFO="$d/sysinfo" MIB=64 PASSES=40 busybox sh "$ladder" >"$d/log" 2>&1 &
lpid=$!; sleep 3; kill -TERM "$lpid"; wait "$lpid"
expect "Boost off"; stop

echo "connection dropped with boost on"; start
# The reader goes away during the first boost step, like a closed SSH session.
ladder_env MIB=8 PASSES=8 ROUNDS=5 busybox sh "$ladder" 2>/dev/null | head -n 17 >"$d/log"
sleep 5
expect "round 1/5"; stop

if [ "$fails" -ne 0 ]; then echo "$fails check(s) failed"; exit 1; fi
echo "all tests passed"
