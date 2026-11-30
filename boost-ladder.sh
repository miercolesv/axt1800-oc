#!/bin/sh
# boost-ladder.sh: step a GL-AXT1800 through its experimental boost clocks.
#
# Run it from a computer so the log survives a hang:
#   ssh root@192.168.1.1 'sh -s' < boost-ladder.sh | tee ladder.log
#
# At each boost step it checks the clock the driver set, hashes a random block
# on all four cores and compares the result with a reference taken at the stock
# clock, compares the speed-up with the clock ratio, and watches the CPU
# temperature. It stops at the first step that fails, and always switches boost
# off on exit, so the router is back at stock clocks however the script ends.
#
# Settings (put them before "sh -s", e.g. 'ROUNDS=60 STEPS=1488000 sh -s'):
#   STEPS       boost steps to test, in kHz (default: all, lowest first)
#   ROUNDS      rounds per boost step (default 5; use 300 for a ~10 minute soak)
#   BASE_ROUNDS rounds at the stock clock for the reference (default 5)
#   MIB         size of the random block in MiB (default 16)
#   BLOCK_KIB   block size in KiB instead; 128 fits in the CPU cache, which
#               takes memory speed out of the speed-up figures
#   PASSES      hashes of the block per core per round (default 4)
#   TEMP_LIMIT  stop above this CPU temperature, in millidegrees C (default 95000)
#   MIN_SCALING fail a step whose speed-up is below this percentage of its
#               clock ratio (default 98)

set -eu

ROUNDS=${ROUNDS:-5}
BASE_ROUNDS=${BASE_ROUNDS:-5}
MIB=${MIB:-16}
PASSES=${PASSES:-4}
TEMP_LIMIT=${TEMP_LIMIT:-95000}
MIN_SCALING=${MIN_SCALING:-98}
SYS=${SYS:-/sys}
SYSINFO=${SYSINFO:-/tmp/sysinfo}
BLOCK_KIB=${BLOCK_KIB:-$((MIB * 1024))}

cpu=$SYS/devices/system/cpu/cpufreq
p=$cpu/policy0
work=/tmp/boost-ladder.$$

log() { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*"; }
die() { log "STOP: $*" >&2; exit 1; }

# Centiseconds since boot. "1${x}-100" avoids octal parsing of e.g. "08".
now_cs() {
	read -r up _ </proc/uptime
	echo $(( ${up%.*} * 100 + 1${up#*.} - 100 ))
}

mhz() { echo "$(( $1 / 1000 )) MHz"; }

tz=
for z in "$SYS"/class/thermal/thermal_zone*; do
	[ -r "$z/type" ] && [ "$(cat "$z/type")" = cpu-thermal ] && tz=$z/temp
done
temp() { if [ -n "$tz" ]; then cat "$tz"; else echo 0; fi; }

# ------------------------------------------------------------------ checks

read -r board <"$SYSINFO/board_name"
case $board in
glinet,gl-axt1800 | glinet,axt1800) ;;
*) die "this is $board, not a GL-AXT1800" ;;
esac
[ -e "$cpu/boost" ] || die "no boost switch: this firmware has no boost entries"
[ "$(cat "$cpu/boost")" = 0 ] || die "boost is already on; run: echo 0 > $cpu/boost"
grep -qw performance "$p/scaling_available_governors" || die "the performance governor is missing"

# The highest non-boost frequency. Not cpuinfo_max_freq: the kernel leaves that
# at the top boost step after boost has been on once since boot.
stock=0
# shellcheck disable=SC2013  # one line of space-separated values
for f in $(cat "$p/scaling_available_frequencies"); do [ "$f" -le "$stock" ] || stock=$f; done
[ "$stock" -gt 0 ] || die "the kernel lists no CPU frequencies"
# Word splitting on purpose: it trims the trailing space the kernel prints.
# shellcheck disable=SC2046,SC2005
available=$(echo $(cat "$p/scaling_boost_frequencies"))
[ -n "${available# }" ] || die "the kernel lists no boost frequencies"
steps=${STEPS:-$available}
for f in $steps; do
	case " $available " in *" $f "*) ;; *) die "$f kHz is not a boost step ($available)" ;; esac
done
first=${steps%% *}

log "Board $board, stock ceiling $(mhz "$stock"), boost steps: $steps"
log "Each round hashes a ${BLOCK_KIB} KiB block $PASSES times on each of 4 cores; $BASE_ROUNDS rounds at stock, $ROUNDS per boost step."
[ -n "$tz" ] || log "No cpu-thermal zone found; temperatures are not checked."

# ----------------------------------------------------------------- cleanup

governor=$(cat "$p/scaling_governor")
pids=
# shellcheck disable=SC2317  # called by the EXIT trap
cleanup() {
	trap - EXIT
	# Output may have nowhere to go now; keep going until boost is off.
	trap '' PIPE
	# shellcheck disable=SC2086
	[ -z "$pids" ] || kill $pids 2>/dev/null || true
	echo 0 >"$cpu/boost" 2>/dev/null || true
	echo "$governor" >"$p/scaling_governor" 2>/dev/null || true
	rm -rf "$work"
	log "Boost off, governor '$governor' restored, clock limit $(mhz "$(cat "$p/scaling_max_freq")")."
}
trap cleanup EXIT
# A closed SSH session sends no hangup; the next write raises SIGPIPE, which
# would otherwise end the script without running cleanup.
trap 'exit 130' HUP INT TERM PIPE

# --------------------------------------------------------------- workload

mkdir -p "$work"
dd if=/dev/urandom of="$work/block" bs=1024 count="$BLOCK_KIB" 2>/dev/null
files=
i=0
while [ $i -lt "$PASSES" ]; do files="$files $work/block"; i=$((i + 1)); done

# Sets $elapsed (centiseconds) and $bad (cores whose hashes differ from $work/ref).
round() {
	start=$(now_cs)
	pids=
	for n in 1 2 3 4; do
		# shellcheck disable=SC2086
		sha256sum $files >"$work/out.$n" &
		pids="$pids $!"
	done
	# shellcheck disable=SC2086
	wait $pids || true
	pids=
	elapsed=$(( $(now_cs) - start ))
	[ -e "$work/ref" ] || cp "$work/out.1" "$work/ref"
	ref=$(cat "$work/ref")
	bad=0
	for n in 1 2 3 4; do [ "$(cat "$work/out.$n")" = "$ref" ] || bad=$((bad + 1)); done
}

# Runs $2 rounds at clock $1 and sets $best (fastest round, centiseconds).
# Stops the script on a wrong hash, a clock change or the temperature limit.
run_rounds() {
	best=
	r=1
	while [ $r -le "$2" ]; do
		log "  round $r/$2 running..."
		round
		t=$(temp)
		now=$(cat "$p/cpuinfo_cur_freq")
		log "  round $r/$2: $((elapsed * 10)) ms, hashes $((4 - bad))/4 correct, CPU $((t / 1000)) C, clock $(mhz "$now")"
		[ "$bad" -eq 0 ] || fail "$(mhz "$1"): $bad of 4 cores computed a wrong hash"
		[ "$now" = "$1" ] || fail "$(mhz "$1"): the clock dropped to $(mhz "$now") during the round (thermal throttling?)"
		[ "$t" -lt "$TEMP_LIMIT" ] || fail "$(mhz "$1"): CPU reached $((t / 1000)) C (limit $((TEMP_LIMIT / 1000)) C)"
		if [ -z "$best" ] || [ "$elapsed" -lt "$best" ]; then best=$elapsed; fi
		r=$((r + 1))
	done	# A round shorter than the 10 ms timer step would divide by zero below.
	[ "$best" -gt 0 ] || best=1
}

passed=
summary=
fail() {
	log "FAIL at $*"
	finish 1
}
finish() {
	log "Summary (stock $(mhz "$stock"), fastest round $((base * 10)) ms):"
	printf '%s' "$summary"
	if [ -n "$passed" ]; then
		log "Highest step that passed: $(mhz "$passed") (+$(( (passed - stock) * 1000 / stock / 10 )).$(( (passed - stock) * 1000 / stock % 10 ))% over stock)."
	else
		log "No boost step passed."
	fi
	exit "$1"
}

# ---------------------------------------------------------------- baseline

log "=== Stock $(mhz "$stock"): reference hashes and baseline speed"
echo performance >"$p/scaling_governor"
sleep 1
base=0
run_rounds "$stock" "$BASE_ROUNDS"
base=$best

# ----------------------------------------------------------------- ladder

# Turning boost on raises the clock limit to the top step at once. It is done
# under schedutil, which keeps an idle CPU at a low clock, and the limit is
# capped at the first step on the next line, before performance is selected.
log "Enabling boost, capped at $(mhz "$first")"
grep -qw schedutil "$p/scaling_available_governors" && echo schedutil >"$p/scaling_governor"
echo 1 >"$cpu/boost"
echo "$first" >"$p/scaling_max_freq"
echo performance >"$p/scaling_governor"

for f in $steps; do
	log "=== $(mhz "$f"): setting the clock"
	echo "$f" >"$p/scaling_max_freq"
	sleep 1
	now=$(cat "$p/cpuinfo_cur_freq")
	[ "$now" = "$f" ] || fail "$(mhz "$f"): the driver reports $(mhz "$now")"
	run_rounds "$f" "$ROUNDS"
	expected=$(( f * 1000 / stock ))
	measured=$(( base * 1000 / best ))
	line="  $(mhz "$f"): fastest $((best * 10)) ms, speed-up x$((measured / 1000)).$(printf '%03d' $((measured % 1000))) for a clock ratio of x$((expected / 1000)).$(printf '%03d' $((expected % 1000))), runs like $(( stock * measured / 1000000 )) MHz"
	log "$line"
	# The hashing scales with the clock: on a tested unit, steps that ran at
	# their clock scaled within 0.5%. Less speed-up than the clock ratio means
	# the CPU is not running at the clock the driver reports.
	[ $((measured * 100)) -ge $((expected * MIN_SCALING)) ] ||
		fail "$(mhz "$f"): speed-up is below $MIN_SCALING% of the clock ratio; the CPU runs like $(( stock * measured / 1000000 )) MHz"
	summary="$summary$line
"
	passed=$f
done

finish 0
