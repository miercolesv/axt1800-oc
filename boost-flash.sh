#!/bin/sh
# boost-flash.sh IMAGE: flash a boosted GL-AXT1800 sysupgrade image over SSH,
# keeping settings. Run it on the router:
#   scp -O axt1800-boost-sysupgrade.bin boost-flash.sh root@192.168.1.1:/tmp/
#   ssh root@192.168.1.1 sh /tmp/boost-flash.sh /tmp/axt1800-boost-sysupgrade.bin
#
# A plain sysupgrade keeps settings but not packages added after install. On
# ppe-nss firmware this script writes those packages to /etc/ppe-update/packages
# first, the list that "ppe-update update" writes, and ppe-nss reinstalls them
# from its feed after the reboot. On other firmware it prints them instead.

set -eu

log() { printf '[boost-flash] %s\n' "$*"; }
die() { log "STOP: $*" >&2; exit 1; }

img=${1:-}
if [ -z "$img" ] || [ ! -f "$img" ]; then die "usage: sh boost-flash.sh /tmp/IMAGE.bin"; fi

read -r board </tmp/sysinfo/board_name
case $board in
glinet,gl-axt1800 | glinet,axt1800) ;;
*) die "this is $board, not a GL-AXT1800" ;;
esac

log "Image: $img"
log "SHA-256: $(sha256sum "$img" | cut -d' ' -f1)"
# The stock device tree has no boost entries; a boosted one contains this name.
grep -q turbo-mode "$img" || die "no boost entries in this image; build it with build_images.py"
log "Asking sysupgrade to check the image..."
sysupgrade -T "$img" || die "sysupgrade rejected the image"
log "sysupgrade accepts the image."

# Packages added on top of the image, and image packages that were removed,
# computed the way ppe-update does it (removals are kept as "!name").
tmp=/tmp/boost-flash.$$
mkdir -p "$tmp"
sed 's/[@<>=~].*//' /etc/apk/world | sort -u >"$tmp/world"
sed 's/[@<>=~].*//' /rom/etc/apk/world 2>/dev/null | grep -v '^!' | sort -u >"$tmp/rom" || true
{
	grep -vxF -f "$tmp/rom" "$tmp/world" || true
	grep -vxF -f "$tmp/world" "$tmp/rom" | sed 's/^/!/' || true
} | sort -u >"$tmp/extras"

if [ -r /etc/ppe-release ]; then
	# shellcheck disable=SC1091
	. /etc/ppe-release
	log "ppe-nss firmware, release ${TAG:-unknown}."
	if [ -s "$tmp/extras" ]; then
		mkdir -p /etc/ppe-update
		cp "$tmp/extras" /etc/ppe-update/packages
		log "Packages to reinstall after the reboot: $(tr '\n' ' ' <"$tmp/extras")"
	else
		log "No packages were added on top of the image."
	fi
	if [ "$(uci -q get ppe-update.main.auto)" = 1 ]; then
		log "Note: automatic updates are on. The next ppe-nss release replaces this"
		log "image and brings back stock clocks only (boost entries removed)."
	fi
elif [ -s "$tmp/extras" ]; then
	log "These added packages are not kept by sysupgrade; reinstall them afterwards:"
	log "  $(tr '\n' ' ' <"$tmp/extras")"
fi
rm -rf "$tmp"

log "Boost stays off at every boot; it is only on while you switch it on."
log "Flashing in 10 seconds, keeping settings. Press Ctrl-C to cancel."
sleep 10
sysupgrade "$img"
