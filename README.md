# GL-AXT1800 CPU boost

Extra CPU clock steps for the GL.iNet GL-AXT1800 (Slate AX), with scripts to flash them over SSH without a serial console, test them safely and keep the one that works. Boost is off at every boot, so a power-cycle always brings the router back to stock clocks, and the CPU voltage never changes.

**Documentation: [miercolesv.github.io/axt1800-oc](https://miercolesv.github.io/axt1800-oc/)**: install, testing, building and how it works, with macOS/Linux and Windows commands.

## Results (one IPQ6000 unit)

| Clock | Real speed | AES-256-GCM | ChaCha20-Poly1305 |
| --- | ---: | ---: | ---: |
| 1.200 GHz (stock) | ×1.000 | 1899 MB/s | 791 MB/s |
| 1.512 GHz | ×1.264 | 2406 MB/s | 997 MB/s |

All four cores, 16 KiB blocks for encryption, 53 °C under full load with every result correct. Above 1.512 GHz the chip runs no faster, so the IPQ6000 ladder ends there. The 1.5 GHz class ladder (up to 1.968 GHz) is untested.

## Images

Boosted images are built and released automatically every day for each new stable OpenWrt and ImmortalWrt release and each ppe-nss release. Each [release](https://github.com/miercolesv/axt1800-oc/releases) is named after its firmware release, such as `openwrt-25.12.6`, and lists the official image it was built from with its checksum. Only the board's device tree differs from the official image.

## Files

| File | Purpose |
| --- | --- |
| `build_images.py` | Adds the boost steps to an official AXT1800 sysupgrade or RAM image |
| `boost-flash.sh` | Flashes a boosted sysupgrade image on the router, keeping settings |
| `boost-ladder.sh` | Climbs the boost steps with correctness, speed and temperature checks |
| `bench-openssl.sh` | Measures OpenSSL encryption speed at stock and at each step |
| `axt1800-boost.patch` | The same steps for an OpenWrt v25.12.6 source build |
| `ci/release_builds.py` | Builds and releases images for new firmware (run daily by `release.yml`) |
| `tests/` | Test harness for `boost-ladder.sh` and a sysupgrade metadata checker |
| `docs/`, `zensical.toml` | The documentation site |

Every boost step exceeds the chip's rated clock. Test before you rely on it.
