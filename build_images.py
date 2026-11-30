#!/usr/bin/env python3
"""Add the experimental boost ladder to a GL-AXT1800 OpenWrt image.

The input is an official AXT1800 image of either kind:
  *-initramfs-uImage.itb    U-Boot RAM image (serial console trial)
  *-squashfs-sysupgrade.bin flashable image (no serial console needed)

Only the board device tree changes. The kernel, the root filesystem and the
image metadata are copied unchanged, and every checksum is recalculated.
"""

import argparse
import hashlib
import io
import os
import struct
import sys
import tarfile
import tempfile
import zlib
from pathlib import Path

try:
    import libfdt
except ImportError:
    sys.exit("Install python3-libfdt and run with /usr/bin/python3.")

BOARD = "glinet,gl-axt1800"
OPP_TABLE = "/opp-table-cpu"
FDT_IMAGE = "/images/fdt-1"
KERNEL_IMAGE = "/images/kernel-1"

# Stock IPQ6018 OPP table: Hz -> opp-supported-hw. Bit 2 is the IPQ6000
# (1.2 GHz) speed class, bit 1 the 1.5 GHz class, bit 0 the unlimited class.
STOCK_OPPS = {
    864_000_000: 0xF,
    1_056_000_000: 0xF,
    1_200_000_000: 0x4,
    1_320_000_000: 0x3,
    1_440_000_000: 0x3,
    1_512_000_000: 0x2,
    1_608_000_000: 0x1,
    1_800_000_000: 0x1,
}

# Boost steps per speed class, on whole 24 MHz PLL steps. On a tested IPQ6000
# unit the real speed stops rising at about 1.52 GHz (speed-ups measured with
# hashing and OpenSSL stay flat from 1.536 to 1.680 GHz), so its ladder ends at
# 1.512 GHz. The 1.5 GHz class ladder, up to about 30% above its ceiling, is
# untested; it skips 1.800 GHz because a stock node already has that name.
LADDERS = (
    # (class ceiling Hz, speed-bin mask, boost steps Hz)
    (1_200_000_000, 0x4, (1_272_000_000, 1_344_000_000, 1_416_000_000,
                          1_488_000_000, 1_512_000_000)),
    (1_512_000_000, 0x2, (1_584_000_000, 1_656_000_000, 1_728_000_000,
                          1_824_000_000, 1_896_000_000, 1_968_000_000)),
)

FWIMAGE_MAGIC = 0x46577830
FWIMAGE_INFO = 1
TRAILER = struct.Struct(">IIB3xI")


def step(n, total, text):
    print(f"[{n}/{total}] {text}", flush=True)


def info(text):
    print(f"      {text}", flush=True)


# ---------------------------------------------------------------- device tree

def check_stock_table(board):
    table = board.path_offset(OPP_TABLE)
    found = {}
    node = board.first_subnode(table, [libfdt.FDT_ERR_NOTFOUND])
    while node >= 0:
        name = board.get_name(node)
        # A quiet lookup returns an error number when the property is absent.
        if not isinstance(board.getprop(node, "turbo-mode", [libfdt.FDT_ERR_NOTFOUND]), int):
            raise ValueError(f"{name} already has turbo-mode; this image is already boosted")
        hz = board.getprop(node, "opp-hz").as_uint64()
        found[hz] = board.getprop(node, "opp-supported-hw").as_uint32()
        node = board.next_subnode(node, [libfdt.FDT_ERR_NOTFOUND])
    if found != STOCK_OPPS:
        raise ValueError(f"CPU OPP table differs from the stock IPQ6018 table: {found}")
    return table


def boost_dtb(stock_dtb):
    board = libfdt.Fdt(stock_dtb)
    compatible = board.getprop(0, "compatible").as_stringlist()
    if compatible[0] != BOARD:
        raise ValueError(f"Device tree is for {compatible[0]}, not {BOARD}")
    check_stock_table(board)
    info("stock CPU table found: 864 MHz to 1.800 GHz, no boost entries")

    board.resize(board.totalsize() + 8192)
    for ceiling_hz, mask, ladder in LADDERS:
        table = board.path_offset(OPP_TABLE)
        stock = board.subnode_offset(table, f"opp-{ceiling_hz}")
        # opp-microvolt is a placeholder: the board has no cpu-supply, so the
        # kernel never sets a CPU voltage. It is copied for consistency with
        # the stock entries. Read before adding nodes, which shifts offsets.
        voltage = bytes(board.getprop(stock, "opp-microvolt"))
        latency = bytes(board.getprop(stock, "clock-latency-ns"))
        for hz in ladder:
            table = board.path_offset(OPP_TABLE)
            # A stock node of another class may already use the name (1.512 and
            # 1.608 GHz); the kernel skips that one on this class, so only the
            # name has to differ.
            name = f"opp-{hz}"
            if board.subnode_offset(table, name, [libfdt.FDT_ERR_NOTFOUND]) >= 0:
                name += "-boost"
            new = board.add_subnode(table, name)
            board.setprop_u64(new, "opp-hz", hz)
            board.setprop_u32(new, "opp-supported-hw", mask)
            board.setprop(new, "opp-microvolt", voltage)
            board.setprop(new, "clock-latency-ns", latency)
            board.setprop(new, "turbo-mode", b"")
        steps = ", ".join(f"{hz / 1e9:.3f}" for hz in ladder)
        info(f"{ceiling_hz / 1e9:.3f} GHz class: added boost steps {steps} GHz")
    board.pack()
    return bytes(board.as_bytearray())


# ----------------------------------------------------------------------- FIT

def image_hashes(fit, image_path, *, update=False):
    """Check, or refresh, the crc32 and sha1 hashes of one FIT image."""
    image = fit.path_offset(image_path)
    data = fit.getprop(image, "data")
    checksums = {
        "crc32": zlib.crc32(data).to_bytes(4, "big"),
        "sha1": hashlib.sha1(data, usedforsecurity=False).digest(),
    }
    for name, algorithm in (("hash-1", "crc32"), ("hash-2", "sha1")):
        node = fit.subnode_offset(image, name)
        if fit.getprop(node, "algo").as_str() != algorithm:
            raise ValueError(f"Unexpected hash algorithm in {image_path}/{name}")
        if update:
            fit.setprop(node, "value", checksums[algorithm])
        elif fit.getprop(node, "value") != checksums[algorithm]:
            raise ValueError(f"{algorithm} check failed for {image_path}")


def boost_fit(stock_fit):
    fit = libfdt.Fdt(stock_fit)
    image_hashes(fit, KERNEL_IMAGE)
    image_hashes(fit, FDT_IMAGE)
    info("kernel and device tree hashes in the FIT are valid")
    board = boost_dtb(fit.getprop(fit.path_offset(FDT_IMAGE), "data"))
    fit.resize(fit.totalsize() + 8192)
    fit.setprop(fit.path_offset(FDT_IMAGE), "data", board)
    image_hashes(fit, FDT_IMAGE, update=True)
    fit.pack()
    image_hashes(fit, KERNEL_IMAGE)
    image_hashes(fit, FDT_IMAGE)
    info("device tree hashes recalculated and checked")
    return bytes(fit.as_bytearray())


# ---------------------------------------------------------------- sysupgrade

def raw_crc(data):
    """CRC32 as fwtool keeps it: initial ~0 and no final inversion."""
    return zlib.crc32(data) ^ 0xFFFFFFFF


def split_metadata(image):
    """Return (tar payload, metadata block body) of a sysupgrade image."""
    if len(image) < TRAILER.size:
        raise ValueError("Image is too short")
    magic, crc, kind, size = TRAILER.unpack(image[-TRAILER.size:])
    if magic != FWIMAGE_MAGIC:
        raise ValueError("No OpenWrt metadata found at the end of the image")
    if kind != FWIMAGE_INFO:
        raise ValueError("The last block is a signature; this builder expects unsigned images")
    if crc != raw_crc(image[:-TRAILER.size]):
        raise ValueError("Metadata CRC check failed")
    start = len(image) - size
    payload, body = image[:start], image[start:-TRAILER.size]
    if len(payload) >= TRAILER.size and TRAILER.unpack(payload[-TRAILER.size:])[0] == FWIMAGE_MAGIC:
        raise ValueError("Image has more than one metadata block")
    return payload, body


def append_metadata(payload, body):
    block = payload + body
    size = len(body) + TRAILER.size
    # The trailer CRC covers everything before the trailer itself.
    return block + TRAILER.pack(FWIMAGE_MAGIC, raw_crc(block), FWIMAGE_INFO, size)


def boost_sysupgrade(image):
    payload, metadata = split_metadata(image)
    info(f"metadata block valid: {metadata[8:].decode()[:120]}...")
    source = tarfile.open(fileobj=io.BytesIO(payload), mode="r:")
    members = source.getmembers()
    kernels = [m for m in members if m.isfile() and m.name.endswith("/kernel")]
    if len(kernels) != 1 or not kernels[0].name.startswith("sysupgrade-glinet_gl-axt1800/"):
        raise ValueError("Not a GL-AXT1800 sysupgrade image")
    info("tar members: " + ", ".join(m.name for m in members))

    out = io.BytesIO()
    with tarfile.open(fileobj=out, mode="w:", format=tarfile.GNU_FORMAT) as target:
        for member in members:
            data = source.extractfile(member).read() if member.isfile() else None
            if member is kernels[0]:
                data = boost_fit(data)
                member.size = len(data)
            target.addfile(member, io.BytesIO(data) if data is not None else None)
    return append_metadata(out.getvalue(), metadata)


# ---------------------------------------------------------------------- main

def build(stock, expected_sha256):
    total = 4
    step(1, total, f"Reading input ({len(stock)} bytes)")
    digest = hashlib.sha256(stock).hexdigest()
    info(f"sha256 {digest}")
    if expected_sha256 and digest != expected_sha256.lower():
        raise ValueError(f"Input sha256 is not {expected_sha256}")

    if stock[:4] == b"\xd0\x0d\xfe\xed":
        step(2, total, "Input is a U-Boot FIT (RAM image); patching its device tree")
        result = boost_fit(stock)
    else:
        step(2, total, "Input is a sysupgrade image; patching the kernel FIT inside it")
        result = boost_sysupgrade(stock)

    step(3, total, "Checking the result")
    if result[:4] == b"\xd0\x0d\xfe\xed":
        fit = libfdt.Fdt(result)
        image_hashes(fit, KERNEL_IMAGE)
        image_hashes(fit, FDT_IMAGE)
    else:
        payload, _ = split_metadata(result)
        with tarfile.open(fileobj=io.BytesIO(payload), mode="r:") as check:
            kernel = next(m for m in check.getmembers() if m.name.endswith("/kernel"))
            fit = libfdt.Fdt(check.extractfile(kernel).read())
        image_hashes(fit, KERNEL_IMAGE)
        image_hashes(fit, FDT_IMAGE)
    info("all hashes and the metadata CRC are valid")
    return result


def parse_steps(text, ceiling_hz):
    """Comma-separated MHz -> Hz, checked against the class ceiling."""
    steps = tuple(int(mhz) * 1_000_000 for mhz in text.split(","))
    if list(steps) != sorted(set(steps)):
        raise ValueError("steps must be in rising order, without repeats")
    for hz in steps:
        if hz % 24_000_000 or not ceiling_hz < hz <= 2_000_000_000:
            raise ValueError(f"{hz // 1_000_000} MHz: steps must be whole 24 MHz "
                             f"steps above {ceiling_hz // 1_000_000} MHz, at most 2000 MHz")
    return steps


def main():
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("stock", type=Path, help="official AXT1800 .itb or sysupgrade .bin")
    parser.add_argument("output", type=Path, help="new path for the boosted image")
    parser.add_argument("--sha256", help="refuse the input unless it has this SHA-256")
    parser.add_argument("--ipq6000-steps", metavar="MHZ,...",
                        help="replace the 1.2 GHz class ladder, e.g. 1488,1512,1536")
    args = parser.parse_args()
    global LADDERS
    try:
        if args.ipq6000_steps:
            ceiling, mask, _ = LADDERS[0]
            LADDERS = ((ceiling, mask, parse_steps(args.ipq6000_steps, ceiling)), LADDERS[1])
        result = build(args.stock.read_bytes(), args.sha256)
        print("[4/4] Writing output", flush=True)
        # Publish the complete image atomically; an existing file is preserved.
        with tempfile.NamedTemporaryFile(dir=args.output.parent) as scratch:
            scratch.write(result)
            scratch.flush()
            os.link(scratch.name, args.output)
    except FileExistsError:
        parser.exit(1, f"Build failed: {args.output} already exists\n")
    except (OSError, ValueError, tarfile.TarError, libfdt.FdtException) as error:
        parser.exit(1, f"Build failed: {error}\n")
    print(f"{hashlib.sha256(result).hexdigest()}  {args.output}")


if __name__ == "__main__":
    main()
