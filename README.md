# GL-AXT1800 CPU boost ladder

**Documentation: [miercolesv.github.io/axt1800-oc](https://miercolesv.github.io/axt1800-oc/)**: install, testing, building and how it works, with macOS/Linux and Windows commands.

These images give the GL.iNet Slate AX a ladder of experimental boost clocks above the stock CPU ceiling. The kernel picks the ladder for the chip's speed class. Boost is off at every boot, so a power-cycle always brings the router back to stock clocks.

| Speed class | Stock ceiling | Boost steps (GHz) | Top step |
| --- | --- | --- | --- |
| IPQ6000 | 1.200 GHz | 1.272, 1.344, 1.416, 1.488, 1.512 | +26.0% (tested) |
| 1.5 GHz | 1.512 GHz | 1.584, 1.656, 1.728, 1.824, 1.896, 1.968 | +30.16% (untested) |

To find your class, run `cat /sys/devices/system/cpu/cpufreq/policy0/scaling_available_frequencies` on the router. The highest value is 1200000 or 1512000 (kHz). All steps are whole 24 MHz PLL steps. The 1.5 GHz ladder goes from 1.728 to 1.824 GHz because the stock table already has a 1.800 GHz entry for the unlimited class.

## Measured results (one IPQ6000 unit)

The real speed rises with the clock up to 1.512 GHz and stops at about 1.52 GHz. Steps from 1.536 to 1.680 GHz were set and reported by the driver without errors, but every benchmark ran exactly as fast as at 1.512 GHz, so the IPQ6000 ladder ends there. The figures are 4-core results, against 1.200 GHz stock:

| Clock | Hashing (cache-sized block) | AES-256-GCM, 16 KiB | ChaCha20-Poly1305, 16 KiB |
| --- | --- | --- | --- |
| 1.200 GHz (stock) | x1.000 | 1899 MB/s | 791 MB/s |
| 1.488 GHz | x1.245 | 2349 MB/s (x1.236) | 986 MB/s (x1.245) |
| 1.512 GHz | x1.264 | 2406 MB/s (x1.266) | 997 MB/s (x1.259) |
| 1.536 to 1.680 GHz | x1.269 to x1.274 | 2394 to 2403 MB/s | 997 to 1001 MB/s |

The CPU stayed at 51 to 54 °C throughout, with every hash correct. The cause of the cap is unknown; 1.512 GHz is also the rating of the IPQ60xx 1.5 GHz speed class.

Every step exceeds the rating for its class, and the top 1.5 GHz steps exceed the highest operating point in the stock device tree (1.800 GHz). The board has no CPU voltage regulator in its device tree (no `cpu-supply`), so the kernel never changes the CPU voltage. The `opp-microvolt` values in the new entries are copied from the class ceiling and have no effect. Every step runs at whatever fixed voltage the board supplies. Any step may cause a hang, a reboot or wrong results under load. That is what the ladder test is for. [GL.iNet's 1.2 GHz rating](https://www.gl-inet.com/products/gl-axt1800/) · [OpenWrt's 1.512 GHz revision](https://github.com/openwrt/openwrt/blob/v25.12.6/target/linux/qualcommax/patches-6.12/0038-v6.16-arm64-dts-qcom-ipq6018-add-1.5GHz-CPU-Frequency.patch)

The images are on the [Releases](../../releases) page, with `SHA256SUMS`. Only the board device tree differs from the official images; the kernel, root filesystem and image metadata are byte-for-byte the same.

| File | Use |
| --- | --- |
| `axt1800-boost-ppe-nss-20261129T185655Z-sysupgrade.bin` | flash over ppe-nss release `ppe-nss-20261129T185655Z-46298065963` (no serial console) |
| `axt1800-boost-openwrt-25.12.6-sysupgrade.bin` | flash over OpenWrt 25.12.6 (no serial console) |
| `axt1800-boost-openwrt-25.12.6-initramfs.itb` | boot from RAM with a serial console; nothing is written to flash |

## Option A: flash a boosted image (no serial console)

Use the image built from the firmware release you run now, so packages you added can be reinstalled from the same feed. For another ppe-nss release, build your own image (see [Build the images](#build-the-images)). The commands below run on a computer connected to the router; set `router` to its address.

```sh
router=192.168.1.1
img=axt1800-boost-ppe-nss-20261129T185655Z-sysupgrade.bin
sha256sum -c --ignore-missing SHA256SUMS
ssh root@$router 'cat > /tmp/boost.bin' < "$img"
ssh root@$router 'cat > /tmp/boost-flash.sh' < boost-flash.sh
ssh root@$router sh /tmp/boost-flash.sh /tmp/boost.bin
```

`boost-flash.sh` checks the board, checks that the image has boost entries, and runs `sysupgrade -T` before flashing. It keeps your settings. A plain sysupgrade does not keep packages added after install. On ppe-nss the script saves them to `/etc/ppe-update/packages`, the same list `ppe-update update` writes, and ppe-nss reinstalls them after the reboot. On other firmware it prints the list so you can reinstall them yourself. It waits 10 seconds before flashing, so you can still cancel.

If ppe-nss automatic updates are on, the next release replaces this image. That only removes the boost entries.

The flashed image boots with stock clocks, like the official one. If it ever fails to boot, GL.iNet's U-Boot web recovery works without a serial console: hold the reset button while powering on, then open `http://192.168.1.1` from a computer wired to a LAN port at `192.168.1.2/24` and upload GL.iNet's U-Boot firmware for the AXT1800. This erases settings; install OpenWrt or ppe-nss again from there the way you did originally. [GL.iNet U-Boot recovery](https://docs.gl-inet.com/router/en/4/faq/debrick/)

## Option B: boot from RAM (serial console)

1. Download `axt1800-boost-openwrt-25.12.6-initramfs.itb` and check it against `SHA256SUMS`. This is a U-Boot RAM image: flashing it through LuCI, sysupgrade or the recovery page can leave the router unbootable.
2. Connect a computer to a LAN port, give it the wired address `192.168.1.2/24`, and make the image readable in its TFTP server's root as `axt1800-test.itb`.
3. Open the router's serial console at **115200 8N1**, with flow control off. Use a TTL adapter appropriate to the board, cross TX and RX, connect GND, and leave the adapter's power lead disconnected. Power the router normally. At the U-Boot countdown type the indicated stop sequence (usually `gl`). [GL.iNet board pinout, page 6](https://static.gl-inet.com/www/images/products/datasheet/axt1800_datasheet_20230602.pdf) · [GL.iNet U-Boot defaults](https://github.com/gl-inet/uboot-ipq60xx/blob/master/include/configs/ipq6018.h)

At the U-Boot prompt, set the temporary addresses and load the file.

```text
setenv ipaddr 192.168.1.1
setenv serverip 192.168.1.2
tftpboot 0x44000000 axt1800-test.itb
```

After a successful transfer, boot it. The router starts a fresh OpenWrt session in RAM at `192.168.1.1`. Reboot or power-cycle it to return to the installed firmware and configuration. The kernel unpacks to about 21 MB from `0x41000000`, well below the load address. [AXT1800 boot log](https://github.com/openwrt/openwrt/issues/19350)

```text
bootm 0x44000000#config@cp03-c1
```

## Run the ladder test

Run the test from a computer over SSH, so the log stays on the computer even if the router hangs. The serial console, if connected, shows kernel messages at the same time.

```sh
ssh root@$router 'sh -s' < boost-ladder.sh | tee ladder.log
```

The script first measures the stock clock: it hashes a random block on all four cores and keeps the result as the reference. Then it switches boost on and climbs the ladder. At each step it:

- checks that the clock driver reports the requested clock
- runs 5 rounds of the same hashing and compares every core's result with the reference, which catches silent calculation errors as well as hangs
- compares the speed-up with the clock ratio and fails the step below 98% of it (`MIN_SCALING`). Hashing scales with the clock, so a smaller speed-up means the CPU is not running at the reported clock
- stops if the clock drops during a round (thermal throttling) or the CPU passes 95 °C

It stops at the first step that fails, prints a summary with the highest step that passed, and switches boost off however it ends (also on Ctrl-C or a dropped SSH session). If the router hangs, power-cycle it: it comes back at stock clocks. The last `round ... running` line in `ladder.log` shows where it stopped.

A short pass is not proof of stability. Soak the highest passing step for longer, for example 10 minutes:

```sh
ssh root@$router 'ROUNDS=300 STEPS=1512000 sh -s' < boost-ladder.sh | tee soak.log
```

Other settings are listed at the top of the script.

### On Windows

PowerShell has no `<` input redirection, so pass the script through `cmd /c`. Download the scripts with `curl.exe` rather than cloning, so they keep Linux line endings:

```powershell
curl.exe -fLO https://raw.githubusercontent.com/miercolesv/axt1800-oc/main/boost-flash.sh
curl.exe -fLO https://raw.githubusercontent.com/miercolesv/axt1800-oc/main/boost-ladder.sh
scp axt1800-boost-ppe-nss-20261129T185655Z-sysupgrade.bin boost-flash.sh root@192.168.1.1:/tmp/
ssh root@192.168.1.1 sh /tmp/boost-flash.sh /tmp/axt1800-boost-ppe-nss-20261129T185655Z-sysupgrade.bin
cmd /c "ssh root@192.168.1.1 sh -s < boost-ladder.sh" | Tee-Object ladder.log
cmd /c "ssh root@192.168.1.1 ROUNDS=300 STEPS=1512000 sh -s < boost-ladder.sh" | Tee-Object soak.log
```

Plain `scp` needs an SFTP server on the router, which ppe-nss has. On firmware with Dropbear, use `scp -O`.

## Measure real-world gain

`bench-openssl.sh` measures encryption speed with `openssl speed` on all 4 cores, at stock and at each boost step: AES-256-GCM and ChaCha20-Poly1305 (the cipher WireGuard uses), with 16 KiB blocks. It prints each cipher's speed, the gain over stock and the clock that gain corresponds to, and switches boost off on exit. It needs `openssl`, which ppe-nss includes (`apk add openssl-util` elsewhere).

```sh
ssh root@$router 'sh -s' < bench-openssl.sh | tee bench.log
```

## Use a boost step

Turning boost on immediately raises the clock limit to the top step, so set your step's limit straight after it:

```sh
cpu=/sys/devices/system/cpu/cpufreq
echo 1 > $cpu/boost; echo 1512000 > $cpu/policy0/scaling_max_freq
```

`echo 0 > $cpu/boost` returns to stock clocks at once. To use a step at every boot, put that line before `exit 0` in `/etc/rc.local`, but only after a long soak test at that step. Watch the temperature with `cat /sys/class/thermal/thermal_zone*/temp` and the kernel log with `logread -f`.

## Build the images

On Debian or Ubuntu, install `python3-libfdt` and `curl`. `build_images.py` accepts an official AXT1800 `initramfs-uImage.itb` or `squashfs-sysupgrade.bin`. It checks that the board is an AXT1800 and the CPU table is the stock one. It checks every existing hash before changing anything, then adds the ladder and recalculates the FIT hashes and the sysupgrade metadata checksum. `--sha256` refuses any other input. The output path must be new.

OpenWrt 25.12.6 (the published `.itb` and `.bin` are built this way):

```sh
base=https://downloads.openwrt.org/releases/25.12.6/targets/qualcommax/ipq60xx
stock=openwrt-25.12.6-qualcommax-ipq60xx-glinet_gl-axt1800
curl -fLO "$base/$stock-initramfs-uImage.itb"
curl -fLO "$base/$stock-squashfs-sysupgrade.bin"
/usr/bin/python3 build_images.py --sha256 467763e08d4489c93d3c61678949fe2771add56133e44da2ee9313cbace6495a \
  "$stock-initramfs-uImage.itb" axt1800-boost-openwrt-25.12.6-initramfs.itb
/usr/bin/python3 build_images.py --sha256 efa0a939e069ff27be6837e8a1397960e1d7d48ed6a08c5620e6f07617485f31 \
  "$stock-squashfs-sysupgrade.bin" axt1800-boost-openwrt-25.12.6-sysupgrade.bin
```

The ppe-nss release your router runs (the checksum comes from the release's board list):

```sh
tag=$(ssh root@$router '. /etc/ppe-release; echo $TAG')
img=openwrt-qualcommax-ipq60xx-glinet_gl-axt1800-squashfs-sysupgrade.bin
curl -fLO "https://github.com/JuliusBairaktaris/Qualcommax_NSS_Builder/releases/download/$tag/$img"
sha=$(curl -fsSL "https://ppenss.github.io/$tag/boards.json" | python3 -c \
  'import json, sys; print(next(b["sha256"] for b in json.load(sys.stdin) if b["board"] == "glinet,gl-axt1800"))')
/usr/bin/python3 build_images.py --sha256 "$sha" "$img" axt1800-boost-sysupgrade.bin
```

`--ipq6000-steps` replaces the 1.2 GHz class ladder with your own steps in MHz (whole 24 MHz steps), for example a fine ladder that maps where the speed stops scaling:

```sh
/usr/bin/python3 build_images.py --sha256 "$sha" \
  --ipq6000-steps 1272,1344,1416,1488,1512,1536,1560,1584,1608,1632,1656,1680 \
  "$img" axt1800-probe-sysupgrade.bin
```

For a full OpenWrt source build, `axt1800-boost.patch` adds the same ladder to the AXT1800 board source. Apply it with `git apply /path/to/axt1800-boost.patch` in an OpenWrt checkout at tag `v25.12.6`, selecting profile `glinet_gl-axt1800` under `qualcommax/ipq60xx`. [Official OpenWrt images and checksums](https://downloads.openwrt.org/releases/25.12.6/targets/qualcommax/ipq60xx/) · [OpenWrt board source](https://github.com/openwrt/openwrt/blob/v25.12.6/target/linux/qualcommax/files/arch/arm64/boot/dts/qcom/ipq6000-gl-axt1800.dts)

## Tests

`tests/run-ladder-tests.sh` runs `boost-ladder.sh` under busybox ash against a fake cpufreq tree (`tests/fake-sysfs.sh`). It covers the speed-up check, a wrong hash on one core, a bad `STEPS` value and an interrupted run and a dropped connection, and checks that each one leaves boost off. `tests/check_metadata.py` lists the metadata blocks at the end of a sysupgrade image and checks their CRCs.
