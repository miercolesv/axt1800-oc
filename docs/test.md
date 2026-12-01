# Test and enable

Climb the boost steps, keep the highest one that really runs faster, soak it, then make it the default at boot.

The commands assume the `router` variable and the scripts from the [install steps](install.md), in the current folder. Every script runs from your computer over SSH, so its log stays on your computer even if the router hangs.

!!! success "The scripts always switch boost off when they end"
    Whether they finish, fail, are stopped with Ctrl-C or lose the SSH connection, the router goes back to stock clocks. If the router hangs, power-cycle it: it boots at stock clocks.

## 1. Run the ladder

=== "macOS / Linux"

    ```sh
    ssh root@$router 'sh -s' < boost-ladder.sh | tee ladder.log
    ```

=== "Windows (PowerShell)"

    ```powershell
    cmd /c "ssh root@$router sh -s < boost-ladder.sh" | Tee-Object ladder.log
    ```

    PowerShell has no `<` input redirection, so the script goes through `cmd /c`, which passes it unchanged.

The script first runs at the stock clock: it hashes a random block on all four cores and keeps the results as the reference. Then it switches boost on and climbs the steps. At each step it:

- checks that the clock driver reports the requested clock;
- runs 5 rounds and compares every core's result with the reference, which catches silent calculation errors as well as hangs;
- compares the speed-up with the clock ratio, and prints the clock the CPU *runs like*;
- stops if the clock drops during a round (thermal throttling) or the CPU passes 95 °C.

It stops at the first step that fails and prints a summary with the highest step that passed. A step fails when:

| Message | Meaning |
| --- | --- |
| computed a wrong hash | The CPU made errors at this clock. Do not use it. |
| speed-up is below 98% of the clock ratio | The driver reports the clock, but the CPU is not running that fast. Higher steps give nothing. |
| the clock dropped during the round | The CPU throttled, most likely from heat. |
| CPU reached … C | Over the temperature limit (95 °C by default). |

### Reading the summary

```text
1488 MHz: fastest 2650 ms, speed-up x1.245 for a clock ratio of x1.240, runs like 1494 MHz
1512 MHz: fastest 2610 ms, speed-up x1.264 for a clock ratio of x1.260, runs like 1516 MHz
```

When *runs like* matches the requested clock, the step is real. When it stops rising while the clock goes up, you have reached the chip's real ceiling. See [how this is measured](how-it-works.md#measuring-the-real-speed).

### Optional: rule out memory speed

The default 16 MiB block is read from RAM on every pass, and RAM does not speed up with the CPU, so the speed-up can flatten slightly at high clocks for that reason alone. A 128 KiB block stays in the CPU's cache and measures the clock alone:

=== "macOS / Linux"

    ```sh
    ssh root@$router 'BLOCK_KIB=128 PASSES=800 sh -s' < boost-ladder.sh | tee cache.log
    ```

=== "Windows (PowerShell)"

    ```powershell
    cmd /c "ssh root@$router BLOCK_KIB=128 PASSES=800 sh -s < boost-ladder.sh" | Tee-Object cache.log
    ```

## 2. Soak the step you want

A ladder run is short. Before you rely on a step, run it under full load for longer: 60 rounds take about 2 minutes, 300 rounds about 10.

=== "macOS / Linux"

    ```sh
    ssh root@$router 'ROUNDS=60 STEPS=1512000 sh -s' < boost-ladder.sh | tee soak.log
    ```

=== "Windows (PowerShell)"

    ```powershell
    cmd /c "ssh root@$router ROUNDS=60 STEPS=1512000 sh -s < boost-ladder.sh" | Tee-Object soak.log
    ```

Ideally run it while the router carries normal traffic, so the heat is realistic.

## 3. Optional: measure real-world gain

`bench-openssl.sh` runs `openssl speed` on all four cores at stock and at each step, for AES-256-GCM and ChaCha20-Poly1305 (the cipher WireGuard uses), with 16 KiB blocks. It needs `openssl`: ppe-nss includes it, and on OpenWrt and ImmortalWrt you install it with `apk add openssl-util`.

=== "macOS / Linux"

    ```sh
    ssh root@$router 'sh -s' < bench-openssl.sh | tee bench.log
    ```

=== "Windows (PowerShell)"

    ```powershell
    cmd /c "ssh root@$router sh -s < bench-openssl.sh" | Tee-Object bench.log
    ```

## 4. Make it the default at boot

Add one line to `/etc/rc.local`, before `exit 0`. In LuCI it is System → Startup → Local Startup.

```sh
echo 1 > /sys/devices/system/cpu/cpufreq/boost; echo 1512000 > /sys/devices/system/cpu/cpufreq/policy0/scaling_max_freq
```

Use your own step in place of `1512000`. Turning boost on raises the limit to the top step at once, so both commands go on one line. From macOS or Linux you can add the line over SSH instead:

```sh
ssh root@$router "sed -i '/^exit 0/i echo 1 > /sys/devices/system/cpu/cpufreq/boost; echo 1512000 > /sys/devices/system/cpu/cpufreq/policy0/scaling_max_freq' /etc/rc.local"
```

Reboot, then check. It should print `1` and your step:

=== "macOS / Linux"

    ```sh
    ssh root@$router cat /sys/devices/system/cpu/cpufreq/boost /sys/devices/system/cpu/cpufreq/policy0/scaling_max_freq
    ```

=== "Windows (PowerShell)"

    ```powershell
    ssh "root@$router" cat /sys/devices/system/cpu/cpufreq/boost /sys/devices/system/cpu/cpufreq/policy0/scaling_max_freq
    ```

The governor stays `schedutil`, so the CPU only reaches the step under load and idles low otherwise. `/etc/rc.local` is kept across sysupgrades. If you later flash an image without boost steps, the line fails harmlessly and the router runs at stock clocks.

## Switch it off

To return to stock clocks now, run `echo 0 > /sys/devices/system/cpu/cpufreq/boost` on the router. To stop it at boot, delete the line from `/etc/rc.local`. If the router ever freezes or reboots on its own, do both.

## Script settings

Put settings before `sh -s`, as in the soak command. For several steps, quote them: `STEPS='1488000 1512000'`.

### boost-ladder.sh

| Setting | Default | Meaning |
| --- | --- | --- |
| `STEPS` | all | Boost steps to test, in kHz, lowest first |
| `ROUNDS` | 5 | Rounds per boost step |
| `BASE_ROUNDS` | 5 | Rounds at the stock clock for the reference |
| `MIB` | 16 | Size of the random block, in MiB |
| `BLOCK_KIB` | from `MIB` | Block size in KiB instead; 128 fits in the CPU cache |
| `PASSES` | 4 | Hashes of the block per core per round |
| `TEMP_LIMIT` | 95000 | Stop above this CPU temperature, in millidegrees C |
| `MIN_SCALING` | 98 | Fail a step whose speed-up is below this percentage of its clock ratio |

### bench-openssl.sh

| Setting | Default | Meaning |
| --- | --- | --- |
| `STEPS` | all | Boost steps to test, in kHz |
| `DURATION` | 5 | Seconds per cipher per clock |
| `CIPHERS` | `aes-256-gcm chacha20-poly1305` | OpenSSL cipher names |
