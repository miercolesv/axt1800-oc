# How it works

The boost is a handful of extra entries in the CPU's clock table. This page covers where they live, how they are switched on and how their effect is measured.

## The CPU clock table

The kernel takes the CPU's allowed clocks from the board's device tree. Each entry (an *operating point*) names a frequency and the chip versions it applies to. The AXT1800's IPQ60xx chips come in speed classes, fused into each chip, and the kernel enables only the entries for that class:

| Stock entry | IPQ6000 (bit 2) | 1.5 GHz class (bit 1) | Unlimited (bit 0) |
| --- | :---: | :---: | :---: |
| 864 MHz, 1.056 GHz | yes | yes | yes |
| 1.200 GHz | yes | | |
| 1.320 GHz, 1.440 GHz | | yes | yes |
| 1.512 GHz | | yes | |
| 1.608 GHz, 1.800 GHz | | | yes |

The images add entries marked `turbo-mode` for the IPQ6000 and 1.5 GHz classes. Every step is a whole multiple of 24 MHz, the reference clock the CPU's clock generator multiplies.

## Boost: off until you switch it on

The kernel treats `turbo-mode` entries as boost frequencies. They are listed in `scaling_boost_frequencies` but unused until `/sys/devices/system/cpu/cpufreq/boost` is set to 1, and that switch starts at 0 on every boot (checked in the kernel source for 6.12 and 6.18). So a boosted image boots and runs exactly like the official one until you switch boost on, and a power-cycle always undoes it.

Switching boost on immediately raises the clock limit to the top boost step. The scripts and the `rc.local` line therefore set the limit to the chosen step right after, and the scripts do it while the `schedutil` governor keeps the idle CPU at a low clock.

## The voltage does not change

The AXT1800's device tree has no CPU voltage regulator (no `cpu-supply`), so the kernel never changes the CPU voltage: every clock runs at the fixed voltage the board supplies. The voltage values in the new entries are copied from the stock ceiling and have no effect.

Extra voltage is the main cause of long-term wear from overclocking, and it is absent here. A higher clock at the same voltage mostly means a little more heat. The realistic risk is instability, meaning calculation errors or freezes, and that is what [the ladder test](test.md) looks for.

## Measuring the real speed

The clock driver reports the clock it programmed, not the speed the CPU achieves. The scripts measure the speed instead. Each round does the same fixed work, so its time is inversely proportional to the real clock:

```text
real clock = stock clock × (stock round time ÷ round time at the step)
```

On the tested IPQ6000, with stock rounds of 3300 ms:

| Driver reports | Expected round | Measured round | Runs like |
| --- | ---: | ---: | ---: |
| 1.488 GHz | 2661 ms | 2650 ms | 1494 MHz |
| 1.512 GHz | 2619 ms | 2610 ms | 1517 MHz |
| 1.536 GHz | 2578 ms | 2600 ms | 1523 MHz |
| 1.608 GHz | 2463 ms | 2590 ms | 1529 MHz |
| 1.680 GHz | 2357 ms | 2600 ms | 1523 MHz |

Up to 1.512 GHz the measured times match the expected ones within 0.5%, which shows the method tracks the clock. Above it the round time stays at about 2600 ms: the CPU runs at about 1.52 GHz however high the requested clock. The test used a block that fits in the CPU cache, so memory speed plays no part. OpenSSL AES-256-GCM, which uses the CPU's crypto instructions, and ChaCha20-Poly1305, which uses its vector unit, flatten at the same point. The cause of the cap is unknown; 1.512 GHz is also the rating of the 1.5 GHz speed class.

## What changes in the image

A sysupgrade image is a tar archive holding the kernel and the root filesystem, followed by a metadata block that `sysupgrade` checks. The kernel file is a U-Boot FIT image containing the compressed kernel and the board's device tree, each protected by CRC32 and SHA-1 hashes.

- The builder adds the boost entries to the device tree and recalculates the device tree's hashes.
- It rebuilds the tar archive with the new kernel file, keeping the root filesystem and the other entries byte for byte.
- It copies the metadata unchanged and recalculates its checksum.

Official OpenWrt, ppe-nss and ImmortalWrt AXT1800 images carry no signature block. An image with one would be refused, since a signature cannot survive the change.

### Node names

Some steps share a frequency with an entry of another class. The IPQ6000's 1.512 GHz step matches the 1.5 GHz class's stock entry. Custom ladders can also match the unlimited class's stock 1.608 GHz entry or the other class's boost steps. The kernel skips the other class's entry, so duplicate frequencies are fine, but the node names must differ. In device tree source, a second node with the same name merges into the first and silently changes the stock entry's class. The builder and the source patch name such nodes `opp-…-boost`.
