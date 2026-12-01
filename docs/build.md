# Build images

`build_images.py` turns an official AXT1800 image into a boosted one. Use it for firmware without a prebuilt image, or to check the published ones.

## Automatic releases

A [GitHub Actions workflow](https://github.com/miercolesv/axt1800-oc/actions/workflows/release.yml) runs every day at 05:23 UTC. It checks the current stable OpenWrt and ImmortalWrt releases and the releases ppe-nss lists. For each one without a boosted release yet, it:

1. downloads the official AXT1800 image and checks it against the published SHA-256;
2. builds the boosted image with `build_images.py`, the same way as below;
3. publishes a release named after the firmware release, with the images, `SHA256SUMS` and notes listing each source image and its checksum.

It also removes boosted ppe-nss releases that ppe-nss no longer lists, since their packages can no longer be reinstalled. If a future firmware changes the CPU table, the builder refuses it and the run shows as failed, without affecting the other firmware. The script is `ci/release_builds.py`; `--dry-run` builds everything locally without publishing.

## Setup

The builder needs Python with `libfdt`. On Debian or Ubuntu:

```sh
sudo apt install python3-libfdt curl
curl -fLO https://raw.githubusercontent.com/miercolesv/axt1800-oc/main/build_images.py
```

On macOS, run the same commands in a Debian container or virtual machine. On Windows, use WSL.

The builder accepts an AXT1800 `squashfs-sysupgrade.bin` (to flash) or `initramfs-uImage.itb` (to [boot from RAM](ram-boot.md)). It shows each step as it goes and prints the new image's SHA-256 at the end. The output path must be new; it never overwrites a file.

## OpenWrt 25.12

```sh
v=25.12.6
base=https://downloads.openwrt.org/releases/$v/targets/qualcommax/ipq60xx
img=openwrt-$v-qualcommax-ipq60xx-glinet_gl-axt1800-squashfs-sysupgrade.bin
curl -fLO "$base/$img"
sha=$(curl -fsSL "$base/sha256sums" | grep "$img" | cut -d' ' -f1)
/usr/bin/python3 build_images.py --sha256 "$sha" "$img" axt1800-boost-openwrt-$v-sysupgrade.bin
```

For 25.12.6 this reproduces the published image byte for byte; compare the SHA-256 it prints with `SHA256SUMS` in the release.

## ppe-nss

Build from the release the router runs, so packages you added reinstall from the same feed after the flash.

```sh
router=192.168.1.1
tag=$(ssh root@$router '. /etc/ppe-release; echo $TAG')
img=openwrt-qualcommax-ipq60xx-glinet_gl-axt1800-squashfs-sysupgrade.bin
curl -fLO "https://github.com/JuliusBairaktaris/Qualcommax_NSS_Builder/releases/download/$tag/$img"
sha=$(curl -fsSL "https://ppenss.github.io/$tag/boards.json" | python3 -c \
  'import json, sys; print(next(b["sha256"] for b in json.load(sys.stdin) if b["board"] == "glinet,gl-axt1800"))')
/usr/bin/python3 build_images.py --sha256 "$sha" "$img" axt1800-boost-ppe-nss-sysupgrade.bin
```

## ImmortalWrt 25.12

```sh
v=25.12.2
base=https://downloads.immortalwrt.org/releases/$v/targets/qualcommax/ipq60xx
img=immortalwrt-$v-qualcommax-ipq60xx-glinet_gl-axt1800-squashfs-sysupgrade.bin
curl -fLO "$base/$img"
sha=$(curl -fsSL "$base/sha256sums" | grep "$img" | cut -d' ' -f1)
/usr/bin/python3 build_images.py --sha256 "$sha" "$img" axt1800-boost-immortalwrt-$v-sysupgrade.bin
```

Checked on 25.12.2: same image format and stock CPU table as OpenWrt 25.12, kernel 6.12. ImmortalWrt 24.10 has no AXT1800 image.

## What the builder checks

- `--sha256` refuses any input but the official file.
- The board is a GL-AXT1800, and every hash inside the image is valid before anything changes.
- The CPU table is exactly the stock IPQ6018 table, with no boost steps yet. Older firmware with a different table, or an image that is already boosted, is refused.
- The sysupgrade metadata is present and unsigned. A signature would no longer match the changed image, so a signed image is refused rather than broken.
- After the change, every hash and the metadata checksum are checked again.

Only the board's device tree changes. The kernel, root filesystem and metadata are copied unchanged.

## Custom ladder

`--ipq6000-steps` replaces the IPQ6000 ladder with your own steps in MHz. Each must be a whole 24 MHz step above 1200 and at most 2000. A fine ladder like this one maps where the speed stops scaling:

```sh
/usr/bin/python3 build_images.py --sha256 "$sha" \
  --ipq6000-steps 1488,1512,1536,1560,1584,1608,1632,1656,1680 \
  "$img" axt1800-probe-sysupgrade.bin
```

## OpenWrt source builds

`axt1800-boost.patch` adds the same ladder to the AXT1800 board source. In an OpenWrt checkout at tag `v25.12.6`:

```sh
git apply /path/to/axt1800-boost.patch
```

Then build profile `glinet_gl-axt1800` under `qualcommax/ipq60xx`.
