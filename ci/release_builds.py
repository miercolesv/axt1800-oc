#!/usr/bin/env python3
"""Build and release boosted GL-AXT1800 images for new upstream firmware.

Checks the current stable OpenWrt and ImmortalWrt releases and the ppe-nss
releases that ppe-nss lists. Each one without a GitHub release here is built
with build_images.py from the official image and published as a release named
after the firmware (openwrt-25.12.6, immortalwrt-25.12.2, ppe-nss-...), with
the images, SHA256SUMS and notes. ppe-nss releases that ppe-nss no longer lists
are removed here too.

Needs the GitHub CLI (gh) with a token allowed to write releases, and a Python
with libfdt for build_images.py (FDT_PYTHON, default /usr/bin/python3).

  release_builds.py             build and publish what is missing
  release_builds.py --dry-run   build into ./out, publish nothing
  release_builds.py --force     also rebuild existing releases and replace their files
"""

import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
import tempfile
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BUILDER = ROOT / "build_images.py"
FDT_PYTHON = os.environ.get("FDT_PYTHON", "/usr/bin/python3")
REPO = os.environ.get("GITHUB_REPOSITORY", "miercolesv/axt1800-oc")
DOCS = "https://miercolesv.github.io/axt1800-oc/"
PPE_SITE = "https://ppenss.github.io"
PPE_DOWNLOADS = "https://github.com/JuliusBairaktaris/Qualcommax_NSS_Builder/releases/download"
BOARD = "glinet,gl-axt1800"


def log(text=""):
    print(text, flush=True)


def fetch(url):
    request = urllib.request.Request(url, headers={"User-Agent": "axt1800-oc-release"})
    with urllib.request.urlopen(request, timeout=60) as response:
        return response.read()


def fetch_json(url):
    return json.loads(fetch(url))


def download(url, path, sha256):
    """Download with progress and refuse a file whose SHA-256 differs."""
    request = urllib.request.Request(url, headers={"User-Agent": "axt1800-oc-release"})
    digest = hashlib.sha256()
    with urllib.request.urlopen(request, timeout=60) as response, open(path, "wb") as out:
        total = int(response.headers.get("Content-Length") or 0)
        done, shown = 0, -1
        while chunk := response.read(1 << 20):
            out.write(chunk)
            digest.update(chunk)
            done += len(chunk)
            percent = done * 100 // total if total else 0
            if total and percent // 25 != shown:
                shown = percent // 25
                log(f"      {done >> 20} of {total >> 20} MiB")
    if digest.hexdigest() != sha256:
        raise ValueError(f"{url}: SHA-256 {digest.hexdigest()} is not the published {sha256}")
    log("      SHA-256 matches the published checksum")


# ------------------------------------------------------------- upstreams

def openwrt_like(dist, label, host, latest):
    """The current stable release of OpenWrt or ImmortalWrt."""
    version = fetch_json(f"https://{host}/.versions.json")["stable_version"]
    base = f"https://{host}/releases/{version}/targets/qualcommax/ipq60xx"
    sums = {}
    for line in fetch(f"{base}/sha256sums").decode().splitlines():
        sha, _, name = line.partition(" ")
        sums[name.lstrip("*")] = sha
    tag = f"{dist}-{version}"
    prefix = f"{dist}-{version}-qualcommax-ipq60xx-glinet_gl-axt1800"
    files = []
    for kind, suffix in (("squashfs-sysupgrade.bin", "sysupgrade.bin"),
                         ("initramfs-uImage.itb", "initramfs.itb")):
        name = f"{prefix}-{kind}"
        if name in sums:
            files.append({"url": f"{base}/{name}", "name": name, "sha256": sums[name],
                          "out": f"axt1800-boost-{tag}-{suffix}"})
    if not any(f["out"].endswith("sysupgrade.bin") for f in files):
        raise ValueError(f"{label} {version} has no AXT1800 sysupgrade image")
    return [{"tag": tag, "title": f"{label} {version}", "firmware": f"{label} {version}",
             "files": files, "latest": latest}]


def ppe_nss():
    """Every release ppe-nss lists, and the set of their tags."""
    tags = [r["tag"] for r in fetch_json(f"{PPE_SITE}/releases.json")["releases"]]
    builds = []
    for tag in tags:
        board = next((b for b in fetch_json(f"{PPE_SITE}/{tag}/boards.json")
                      if b["board"] == BOARD), None)
        if not board:
            log(f"  {tag}: no AXT1800 image, skipped")
            continue
        builds.append({
            "tag": tag,
            "title": f"ppe-nss {tag.removeprefix('ppe-nss-')}",
            "firmware": f"ppe-nss release {tag}",
            "files": [{"url": f"{PPE_DOWNLOADS}/{tag}/{board['image']}", "name": board["image"],
                       "sha256": board["sha256"], "out": f"axt1800-boost-{tag}-sysupgrade.bin"}],
            "latest": False,
        })
    return builds, set(tags)


# ---------------------------------------------------------------- GitHub

def gh(*args):
    result = subprocess.run(["gh", *args], capture_output=True, text=True)
    if result.returncode:
        raise RuntimeError(f"gh {args[0]} {args[1]} failed: {result.stderr.strip()}")
    return result.stdout


def existing_tags():
    out = gh("api", "--paginate", f"repos/{REPO}/releases?per_page=100", "--jq", ".[].tag_name")
    return set(out.split())


def notes(build, steps):
    rows = "\n".join(f"| `{f['out']}` | `{f['name']}` | `{f['sha256']}` |" for f in build["files"])
    ladders = "\n".join(f"- {line}" for line in steps)
    return f"""Boosted GL-AXT1800 image for {build['firmware']}, built automatically from the official image. Only the CPU clock table changes, and boost is off at every boot.

| File | Built from | Source SHA-256 |
| --- | --- | --- |
{rows}

Boost steps:
{ladders}

The IPQ6000 ladder is tested on one unit; the 1.5 GHz class ladder is untested.

Flash the sysupgrade image over SSH with `boost-flash.sh`, keeping settings: see the [install guide]({DOCS}install/). Then [test the steps]({DOCS}test/) before enabling one at boot. A `.itb` file boots from RAM over TFTP with a serial console and must not be flashed.
"""


# ------------------------------------------------------------------ build

def build_release(build, work):
    folder = work / build["tag"]
    folder.mkdir(parents=True, exist_ok=True)
    outputs, steps = [], []
    for f in build["files"]:
        source = folder / f["name"]
        log(f"    downloading {f['name']}")
        download(f["url"], source, f["sha256"])
        target = folder / f["out"]
        target.unlink(missing_ok=True)
        log(f"    building {f['out']}")
        result = subprocess.run([FDT_PYTHON, "-I", str(BUILDER), "--sha256", f["sha256"],
                                 str(source), str(target)], capture_output=True, text=True)
        for line in result.stdout.splitlines():
            log(f"      {line.strip()}")
        if result.returncode:
            raise RuntimeError(f"build_images.py refused {f['name']}: {result.stderr.strip()}")
        steps = [line.strip().replace("added boost steps", "boost steps")
                 for line in result.stdout.splitlines() if "added boost steps" in line]
        outputs.append(target)
    sums = folder / "SHA256SUMS"
    sums.write_text("".join(f"{hashlib.sha256(p.read_bytes()).hexdigest()}  {p.name}\n"
                            for p in outputs))
    (folder / "notes.md").write_text(notes(build, steps))
    return outputs + [sums], folder / "notes.md"


def publish(build, files, notes_file, exists):
    names = [str(p) for p in files]
    if exists:
        gh("release", "upload", build["tag"], *names, "--clobber", "--repo", REPO)
        gh("release", "edit", build["tag"], "--notes-file", str(notes_file), "--repo", REPO)
        log(f"    replaced the files of release {build['tag']}")
    else:
        gh("release", "create", build["tag"], *names, "--title", build["title"],
           "--notes-file", str(notes_file), f"--latest={'true' if build['latest'] else 'false'}",
           "--repo", REPO)
        log(f"    published release {build['tag']}")


def main():
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--dry-run", action="store_true", help="build into ./out, publish nothing")
    parser.add_argument("--force", action="store_true", help="rebuild existing releases too")
    args = parser.parse_args()

    log("Checking upstream firmware releases")
    builds, failures, ppe_tags = [], [], set()
    for name, find in (
        ("OpenWrt", lambda: openwrt_like("openwrt", "OpenWrt", "downloads.openwrt.org", True)),
        ("ImmortalWrt", lambda: openwrt_like("immortalwrt", "ImmortalWrt", "downloads.immortalwrt.org", False)),
    ):
        try:
            found = find()
            builds += found
            log(f"  {name}: {', '.join(b['tag'] for b in found)}")
        except Exception as error:  # one upstream failing must not stop the others
            failures.append(f"{name}: {error}")
            log(f"  {name}: FAILED to check: {error}")
    try:
        found, ppe_tags = ppe_nss()
        builds += found
        log(f"  ppe-nss: {', '.join(b['tag'] for b in found)}")
    except Exception as error:
        failures.append(f"ppe-nss: {error}")
        log(f"  ppe-nss: FAILED to check: {error}")

    have = existing_tags()
    todo = [b for b in builds if args.force or b["tag"] not in have]
    log(f"Already released: {', '.join(sorted(t for t in have if t in {b['tag'] for b in builds})) or 'none'}")
    log(f"To build: {', '.join(b['tag'] for b in todo) or 'nothing'}")

    work = ROOT / "out" if args.dry_run else Path(tempfile.mkdtemp(prefix="axt1800-release-"))
    for build in todo:
        log(f"=== {build['tag']}")
        try:
            files, notes_file = build_release(build, work)
            if args.dry_run:
                log(f"    dry run: built {', '.join(p.name for p in files)} in {files[0].parent}")
            else:
                publish(build, files, notes_file, build["tag"] in have)
        except Exception as error:
            failures.append(f"{build['tag']}: {error}")
            log(f"    FAILED: {error}")

    # Remove ppe-nss releases that ppe-nss itself no longer lists; their
    # sources are gone, and their packages can no longer be reinstalled.
    if ppe_tags:
        for tag in sorted(t for t in have if t.startswith("ppe-nss-") and t not in ppe_tags):
            if args.dry_run:
                log(f"dry run: would remove release {tag} (no longer listed by ppe-nss)")
            else:
                gh("release", "delete", tag, "--yes", "--cleanup-tag", "--repo", REPO)
                log(f"Removed release {tag}: ppe-nss no longer lists it")

    if failures:
        log("Failures:")
        for failure in failures:
            log(f"  {failure}")
        sys.exit(1)
    log("Done")


if __name__ == "__main__":
    main()
