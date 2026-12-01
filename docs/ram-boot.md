# RAM boot (serial)

Boot a boosted OpenWrt 25.12.6 from RAM, test it, and power-cycle back to your installed firmware. Nothing is written to flash.

You need a 3.3 V USB-to-TTL serial adapter and a TFTP server on your computer. If you just want the boost, [flashing over SSH](install.md) is simpler; this route is for trying it without touching the installed firmware.

!!! danger "Do not flash the RAM image"
    `axt1800-boost-openwrt-25.12.6-initramfs.itb` is a U-Boot RAM image. Flashing it through LuCI, sysupgrade or the recovery page can leave the router unbootable.

## 1. Prepare the image

Download `axt1800-boost-openwrt-25.12.6-initramfs.itb` from the [latest release](https://github.com/miercolesv/axt1800-oc/releases/latest) and check it against `SHA256SUMS`. Put it in your TFTP server's root folder as `axt1800-test.itb`.

## 2. Connect the computer

Wire the computer to a LAN port and give it the address `192.168.1.2`, netmask `255.255.255.0`.

## 3. Open the serial console

Settings: 115200 baud, 8N1, no flow control. Cross TX and RX, connect GND, and leave the adapter's power lead disconnected. The pinout is on page 6 of [GL.iNet's AXT1800 datasheet](https://static.gl-inet.com/www/images/products/datasheet/axt1800_datasheet_20230602.pdf).

## 4. Stop U-Boot and load the image

Power the router normally. At the U-Boot countdown, type the stop sequence it shows (usually `gl`). Then:

```text
setenv ipaddr 192.168.1.1
setenv serverip 192.168.1.2
tftpboot 0x44000000 axt1800-test.itb
```

## 5. Boot it

```text
bootm 0x44000000#config@cp03-c1
```

The router starts a fresh OpenWrt session in RAM at `192.168.1.1`, with default settings. The kernel unpacks to about 21 MB from `0x41000000`, well below the load address.

## 6. Test

Run the [ladder and benchmark](test.md) against `192.168.1.1` as usual. The OpenWrt shell on the serial console shows kernel messages at the same time. A reboot or power-cycle returns to your installed firmware and settings.
