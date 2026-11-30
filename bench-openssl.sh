#!/bin/sh
# bench-openssl.sh: OpenSSL encryption speed on a GL-AXT1800, at the stock
# clock and at each boost step.
#
# Run it from a computer so the log survives a hang:
#   ssh root@192.168.1.1 'sh -s' < bench-openssl.sh | tee bench.log
#
# For each clock it runs "openssl speed" on all 4 cores for each cipher and
# reports the speed with 16 KiB blocks (the size of bulk VPN and TLS traffic),
# the gain over stock and the clock that gain corresponds to. It switches boost
# off on exit, so the router is back at stock clocks however the script ends.
#
# Settings (put them before "sh -s", e.g. 'STEPS="1512000 1680000" sh -s'):
#   STEPS     boost steps to test, in kHz (default: all, lowest first)
#   DURATION  seconds per cipher per clock (default 5)
#   CIPHERS   OpenSSL cipher names (default "aes-256-gcm chacha20-poly1305";
#             ChaCha20-Poly1305 is the cipher WireGuard uses)

set -eu

DURATION=${DURATION:-5}
CIPHERS=${CIPHERS:-aes-256-gcm chacha20-poly1305}
SYS=${SYS:-/sys}
SYSINFO=${SYSINFO:-/tmp/sysinfo}

cpu=$SYS/devices/system/cpu/cpufreq
p=$cpu/policy0

log() { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*"; }
die() { log "STOP: $*" >&2; exit 1; }
mhz() { echo "$(( $1 / 1000 )) MHz"; }
# Ratio in thousandths, printed as x1.234.
ratio() { echo "x$(( $1 / 1000 )).$(printf '%03d' $(( $1 % 1000 )))"; }

tz=
for z in "$SYS"/class/thermal/thermal_zone*; do
	[ -r "$z/type" ] && [ "$(cat "$z/type")" = cpu-thermal ] && tz=$z/temp
done
temp() { if [ -n "$tz" ]; then echo "$(( $(cat "$tz") / 1000 )) C"; else echo "n/a"; fi; }

# ------------------------------------------------------------------ checks

read -r board <"$SYSINFO/board_name"
case $board in
glinet,gl-axt1800 | glinet,axt1800) ;;
*) die "this is $board, not a GL-AXT1800" ;;
esac
command -v openssl >/dev/null || die "openssl is missing; install it with: apk add openssl-util"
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
[ -n "$available" ] || die "the kernel lists no boost frequencies"
steps=${STEPS:-$available}
for f in $steps; do
	case " $available " in *" $f "*) ;; *) die "$f kHz is not a boost step ($available)" ;; esac
done

log "Board $board, stock ceiling $(mhz "$stock"), boost steps: $steps"
log "Ciphers: $CIPHERS; $DURATION s each per clock, on 4 cores; 16 KiB blocks."

# ----------------------------------------------------------------- cleanup

governor=$(cat "$p/scaling_governor")
# shellcheck disable=SC2317  # called by the EXIT trap
cleanup() {
	trap - EXIT
	# Output may have nowhere to go now; keep going until boost is off.
	trap '' PIPE
	echo 0 >"$cpu/boost" 2>/dev/null || true
	echo "$governor" >"$p/scaling_governor" 2>/dev/null || true
	log "Boost off, governor '$governor' restored, clock limit $(mhz "$(cat "$p/scaling_max_freq")")."
}
trap cleanup EXIT
# A closed SSH session sends no hangup; the next write raises SIGPIPE, which
# would otherwise end the script without running cleanup.
trap 'exit 130' HUP INT TERM PIPE

# --------------------------------------------------------------- benchmark

# Prints the 16 KiB result of one cipher in kB/s (OpenSSL's "k" is 1000 bytes).
speed() {
	last=$(openssl speed -seconds "$DURATION" -bytes 16384 -multi 4 -evp "$1" 2>/dev/null | tail -n 1)
	value=${last##* }
	value=${value%k}
	value=${value%%.*}
	case $value in '' | *[!0-9]*) die "could not read the openssl result for $1: $last" ;; esac
	echo "$value"
}

summary=
# Measures every cipher at clock $1; the first call records the stock results.
measure() {
	now=$(cat "$p/cpuinfo_cur_freq")
	[ "$now" = "$1" ] || die "the driver reports $(mhz "$now") instead of $(mhz "$1")"
	for c in $CIPHERS; do
		log "  $c running ($DURATION s)..."
		v=$(speed "$c")
		key=$(echo "$c" | tr -c 'a-z0-9\n' '_')
		eval "base=\${base_$key:-}"
		if [ -z "$base" ]; then
			eval "base_$key=$v"
			line="  $(mhz "$1") $c: $(( v / 1000 )) MB/s (stock)"
		else
			gain=$(( v * 1000 / base ))
			line="  $(mhz "$1") $c: $(( v / 1000 )) MB/s, $(ratio "$gain") over stock for a clock ratio of $(ratio $(( $1 * 1000 / stock ))), runs like $(( stock * gain / 1000000 )) MHz"
		fi
		log "$line, CPU $(temp)"
		summary="$summary$line
"
	done
}

log "=== Stock $(mhz "$stock")"
echo performance >"$p/scaling_governor"
sleep 1
measure "$stock"

# Turning boost on raises the clock limit to the top step at once. It is done
# under schedutil, which keeps an idle CPU at a low clock, and the limit is
# capped at the first step on the next line, before performance is selected.
first=${steps%% *}
log "Enabling boost, capped at $(mhz "$first")"
grep -qw schedutil "$p/scaling_available_governors" && echo schedutil >"$p/scaling_governor"
echo 1 >"$cpu/boost"
echo "$first" >"$p/scaling_max_freq"
echo performance >"$p/scaling_governor"

for f in $steps; do
	log "=== $(mhz "$f")"
	echo "$f" >"$p/scaling_max_freq"
	sleep 1
	measure "$f"
done

log "Summary (16 KiB blocks, 4 cores):"
printf '%s' "$summary"
