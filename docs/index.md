# AXT1800 CPU boost

Extra CPU clock steps for the GL.iNet GL-AXT1800 (Slate AX), with scripts to flash them without a serial console, test them safely and keep the one that works.

| Real CPU speed | ChaCha20-Poly1305 (WireGuard's cipher) | Full load, all four cores |
| :---: | :---: | :---: |
| **+26%** at 1.512 GHz | **997 MB/s**, up from 791 | **53 °C**, no errors |

!!! success "Boost is off at every boot"
    The images only add clock steps; nothing runs faster until you switch boost on. A power-cycle always brings the router back to stock clocks, and the CPU voltage never changes.

<div class="grid cards" markdown>

- [**Install**](install.md): check your chip, flash a boosted image over SSH and keep your settings.
- [**Test and enable**](test.md): find the highest step that really runs faster, then make it the default.
- [**Build images**](build.md): how releases are built, and how to build one yourself.
- [**How it works**](how-it-works.md): what changes in the image, and how the results are measured.

</div>

## Clock steps

The kernel enables the steps for your chip's speed class. All are whole 24 MHz steps of the CPU's clock generator.

| Speed class | Stock ceiling | Boost steps (GHz) | Status |
| --- | --- | --- | --- |
| IPQ6000 | 1.200 GHz | 1.272, 1.344, 1.416, 1.488, 1.512 | Tested: +26% at 1.512 GHz |
| 1.5 GHz | 1.512 GHz | 1.584, 1.656, 1.728, 1.824, 1.896, 1.968 | Untested |

## Measured results

One IPQ6000 unit, all four cores, against 1.200 GHz stock. The real speed rises with the clock up to 1.512 GHz and stops at about 1.52 GHz. Steps from 1.536 to 1.680 GHz ran without errors but no faster, which is why the IPQ6000 ladder ends at 1.512 GHz. See [how this is measured](how-it-works.md#measuring-the-real-speed).

| Clock | Hashing | AES-256-GCM | ChaCha20-Poly1305 |
| --- | ---: | ---: | ---: |
| 1.200 GHz (stock) | ×1.000 | 1899 MB/s | 791 MB/s |
| 1.488 GHz | ×1.245 | 2349 MB/s | 986 MB/s |
| 1.512 GHz | ×1.264 | 2406 MB/s | 997 MB/s |
| 1.536 to 1.680 GHz | ×1.269 to ×1.274 | 2394 to 2403 MB/s | 997 to 1001 MB/s |

Encryption figures use 16 KiB blocks, the size of bulk VPN and TLS traffic. A 60-round soak at 1.512 GHz passed with every result correct at 53 °C.

## Supported firmware

New firmware releases are built and published automatically every day, as a [GitHub release](https://github.com/miercolesv/axt1800-oc/releases) named after the firmware release, such as `openwrt-25.12.6`.

| Firmware | Boosted images |
| --- | --- |
| OpenWrt 25.12 | Built automatically for each new stable release |
| ImmortalWrt 25.12 | Built automatically for each new stable release |
| ppe-nss | Built automatically for each release ppe-nss lists; removed when ppe-nss drops it |
| Older releases of the above | [Build it yourself](build.md) from the official image |
| OpenWrt or ImmortalWrt 24.10 and older | Not supported: their CPU table differs, and the builder refuses it |

!!! warning "Experimental"
    Every boost step exceeds the chip's rated clock. Test before you rely on it, and expect results to vary between units.
