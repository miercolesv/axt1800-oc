# Troubleshooting

## "No such file or directory" from scp

The file is not in the folder your terminal is in. Run the commands from the folder where you downloaded the files, or check what is there with `ls *.bin` (`dir *.bin` on Windows). Browsers may rename a repeated download, for example adding `(1)`; downloading with `curl` as on the [install page](install.md) avoids that.

## scp fails with an sftp or "scp: not found" error

Use the copy line for your firmware. OpenWrt and ImmortalWrt (Dropbear) need `scp -O`; ppe-nss (OpenSSH) needs plain `scp`.

## A script behaves like an older version

GitHub caches files on `raw.githubusercontent.com` for up to 5 minutes, so a download right after a change can return the previous version. Wait a few minutes and download again, or use a link with a commit ID in place of `main`, which is never stale.

## "STOP: boost is already on"

Boost was left on: by a run of an older script version that lost its SSH connection, by your `rc.local` line, or by hand. Current scripts switch it off on any exit. To run a test, switch it off first:

```sh
echo 0 > /sys/devices/system/cpu/cpufreq/boost
```

If an old run might still be going on the router, this stops it and resets the clock settings:

```sh
for d in /tmp/boost-ladder.*; do [ -d $d ] && kill ${d##*.} 2>/dev/null; done
sleep 2
echo 0 > /sys/devices/system/cpu/cpufreq/boost
echo schedutil > /sys/devices/system/cpu/cpufreq/policy0/scaling_governor
rm -rf /tmp/boost-ladder.*
```

## "no boost switch" or "no boost frequencies"

The firmware running on the router has no boost steps: the flash has not happened, or a later update replaced the boosted image. [Flash a boosted image](install.md) again.

## PowerShell: "The '<' operator is reserved for future use"

PowerShell has no input redirection. Run the script through `cmd /c`, as in the Windows tabs on the [test page](test.md).

## ssh warns that the host key changed

A flash that keeps settings keeps the router's SSH key, so this warning is unexpected after one. Check that you are connecting to the right address before accepting a new key. After a flash that erased settings, such as U-Boot recovery, a new key is normal: remove the old one with `ssh-keygen -R` and the router's address.

## The router freezes or reboots after enabling boost at boot

The step is not stable on your unit. Delete the line from `/etc/rc.local`, or pick a lower step.

If the router does not stay up long enough to log in, start it in OpenWrt failsafe mode: press the reset button briefly while the LED blinks fast during boot. Failsafe does not run `rc.local`. Log in with `ssh root@192.168.1.1`, run `mount_root` and remove the line.

## Higher steps pass but are not faster

That is the chip's real ceiling: the driver reports the clock, but the CPU does not run faster. The ladder fails such steps with "speed-up is below 98% of the clock ratio". Keep the highest step whose *runs like* figure still matches its clock. See [why](how-it-works.md#measuring-the-real-speed).
