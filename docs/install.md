# Install

Flash a boosted image over SSH from a computer on the router's network. No serial console is needed, and your settings are kept.

## Before you start

- The router runs [supported firmware](index.md#supported-firmware). For ImmortalWrt or another ppe-nss release, [build your image](build.md) first.
- You can log in with `ssh root@` and the router's address.
- On Windows, use PowerShell (Windows Terminal), which has `ssh`, `scp` and `curl.exe` built in.

Run every command from the same folder, so the downloaded files are where the later commands expect them. Choosing macOS/Linux or Windows on one tab switches all of them.

## 1. Set the router's address and find its release

=== "macOS / Linux"

    ```sh
    cd ~/Downloads
    router=192.168.1.1
    tag=$(ssh root@$router 'if [ -r /etc/ppe-release ]; then . /etc/ppe-release; echo $TAG; else . /etc/openwrt_release; echo $DISTRIB_ID-$DISTRIB_RELEASE | tr A-Z a-z; fi')
    img=axt1800-boost-$tag-sysupgrade.bin
    echo "$tag"
    ```

=== "Windows (PowerShell)"

    ```powershell
    cd $HOME\Downloads
    $router = "192.168.1.1"
    $tag = (ssh "root@$router" 'if [ -r /etc/ppe-release ]; then . /etc/ppe-release; echo $TAG; else . /etc/openwrt_release; echo $DISTRIB_ID-$DISTRIB_RELEASE | tr A-Z a-z; fi').Trim()
    $img = "axt1800-boost-$tag-sysupgrade.bin"
    $tag
    ```

Replace the address with your router's. The last command prints the firmware release the router runs, such as `openwrt-25.12.6`, `immortalwrt-25.12.2` or `ppe-nss-20261129T185655Z-46298065963`. Each boosted release on GitHub has the same name, so the next steps download the image for exactly that release.

To move to another release at the same time, set `tag` to its name from the [Releases page](https://github.com/miercolesv/axt1800-oc/releases). For an image you built yourself, set `img` to its file name and skip the image download in step 3.

## 2. Check your chip's speed class

=== "macOS / Linux"

    ```sh
    ssh root@$router cat /sys/devices/system/cpu/cpufreq/policy0/scaling_available_frequencies
    ```

=== "Windows (PowerShell)"

    ```powershell
    ssh "root@$router" cat /sys/devices/system/cpu/cpufreq/policy0/scaling_available_frequencies
    ```

A highest value of `1200000` (kHz) is the IPQ6000, with the tested ladder up to 1.512 GHz. `1512000` is the faster class, whose ladder has not been tested on any unit yet.

## 3. Download the image and the scripts

=== "macOS / Linux"

    ```sh
    base=https://github.com/miercolesv/axt1800-oc
    curl -fLO "$base/releases/download/$tag/$img"
    curl -fLO "$base/releases/download/$tag/SHA256SUMS"
    for s in boost-flash.sh boost-ladder.sh bench-openssl.sh; do
      curl -fLO "https://raw.githubusercontent.com/miercolesv/axt1800-oc/main/$s"
    done
    grep "$img" SHA256SUMS | shasum -a 256 -c
    ```

=== "Windows (PowerShell)"

    ```powershell
    $base = "https://github.com/miercolesv/axt1800-oc"
    curl.exe -fLO "$base/releases/download/$tag/$img"
    curl.exe -fLO "$base/releases/download/$tag/SHA256SUMS"
    curl.exe -fLO "https://raw.githubusercontent.com/miercolesv/axt1800-oc/main/boost-flash.sh"
    curl.exe -fLO "https://raw.githubusercontent.com/miercolesv/axt1800-oc/main/boost-ladder.sh"
    curl.exe -fLO "https://raw.githubusercontent.com/miercolesv/axt1800-oc/main/bench-openssl.sh"
    $want = (Select-String -SimpleMatch $img SHA256SUMS).Line.Split(" ")[0]
    if ((Get-FileHash $img).Hash -eq $want) { "checksum OK" } else { "CHECKSUM MISMATCH: do not flash" }
    ```

The last command checks the image against the release's checksums and must print `OK`. `shasum` comes with macOS and most Linux systems; `sha256sum -c` works the same.

!!! note "Download fails with error 404"
    There is no boosted image for that release. Images are built automatically for the current stable OpenWrt and ImmortalWrt releases and for the ppe-nss releases ppe-nss lists. Upgrade the router to one of those first, set `tag` to one of them, or [build the image yourself](build.md).

!!! tip "Download with curl, not a Windows clone"
    A repository cloned on Windows can convert the scripts to Windows line endings, which the router's shell cannot run.

## 4. Save a backup of your settings

=== "macOS / Linux"

    ```sh
    ssh root@$router sysupgrade -l
    ssh root@$router sysupgrade -b /tmp/backup.tar.gz
    ssh root@$router cat /tmp/backup.tar.gz > backup.tar.gz
    ```

=== "Windows (PowerShell)"

    ```powershell
    ssh "root@$router" sysupgrade -l
    ssh "root@$router" sysupgrade -b /tmp/backup.tar.gz
    cmd /c "ssh root@$router cat /tmp/backup.tar.gz > backup.tar.gz"
    ```

    The download goes through `cmd /c` because PowerShell's own `>` would change the file's bytes.

`sysupgrade -l` lists the files that will be kept: all of `/etc/config` plus anything in `/etc/sysupgrade.conf`. Add any other file you need to `/etc/sysupgrade.conf` (LuCI: System → Backup / Flash Firmware → Configuration). The backup restores through the same LuCI page.

## 5. Copy the image to the router and flash it

=== "macOS / Linux"

    ```sh
    # OpenWrt or ImmortalWrt:
    scp -O "$img" boost-flash.sh root@$router:/tmp/
    # ppe-nss:
    scp "$img" boost-flash.sh root@$router:/tmp/

    ssh root@$router sh /tmp/boost-flash.sh "/tmp/$img"
    ```

=== "Windows (PowerShell)"

    ```powershell
    # OpenWrt or ImmortalWrt:
    scp -O $img boost-flash.sh "root@${router}:/tmp/"
    # ppe-nss:
    scp $img boost-flash.sh "root@${router}:/tmp/"

    ssh "root@$router" sh /tmp/boost-flash.sh "/tmp/$img"
    ```

Use the `scp` line for your firmware. OpenWrt and ImmortalWrt run the Dropbear SSH server, which needs the older copy method that `-O` selects. ppe-nss runs OpenSSH, which needs the default method. If your `scp` rejects `-O`, leave it out: older versions use that method anyway.

`boost-flash.sh` checks the board, checks that the image contains boost steps and asks `sysupgrade` to test it. It then waits 10 seconds, so you can still cancel with Ctrl-C, and flashes with your settings kept. The SSH session closes when the flash starts; that is expected.

## 6. Wait for the router to come back

=== "macOS / Linux"

    ```sh
    until ping -c1 $router >/dev/null 2>&1; do sleep 5; done; echo "router is back"
    ```

=== "Windows (PowerShell)"

    ```powershell
    while (-not (Test-Connection $router -Count 1 -Quiet)) { Start-Sleep 5 }; "router is back"
    ```

It takes about 3 minutes, and the router keeps its address. It boots at stock clocks. Next: [test the boost steps](test.md).

## Added packages

A plain sysupgrade keeps settings but not packages installed after flashing.

- **ppe-nss:** `boost-flash.sh` saves the list to `/etc/ppe-update/packages`, the same list `ppe-update update` writes. ppe-nss reinstalls those packages from its feed after the reboot.
- **OpenWrt and ImmortalWrt:** the script prints the list before flashing, so you can reinstall the packages with `apk add` afterwards.

!!! note "ppe-nss automatic updates"
    With automatic updates switched on, the next ppe-nss release replaces the boosted image. That only removes the boost steps; the router keeps working at stock clocks.

## If the router does not boot

Only the CPU table changes, so a boosted image boots like the official one. If it ever fails, GL.iNet's U-Boot web recovery works without a serial console:

1. Wire a computer to a LAN port and give it the address `192.168.1.2`, netmask `255.255.255.0`.
2. Hold the reset button while powering on the router, and release it when the LED pattern changes.
3. Open `http://192.168.1.1` and upload GL.iNet's U-Boot firmware for the AXT1800.

This erases settings. Install OpenWrt, ppe-nss or ImmortalWrt again from there, the way you did originally, and restore your backup.
