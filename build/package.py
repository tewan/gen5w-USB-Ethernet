#!/usr/bin/env python3
"""Zip the package and the USB stick installer.
usage: package.py <pkg dir> <build output dir> <result dir>"""
import re
import sys
import zipfile
from pathlib import Path

pkg, built, result = map(Path, sys.argv[1:4])
VERMAGIC = b"vermagic=3.18.24-tcc SMP preempt mod_unload ARMv7 p2v8 \0"   # as the modules on the car
STAGE = "-alpha"   # NEMESIS takes only numbers in package-version; empty for a stable release
MODULES = ("r8152.ko", "asix.ko", "ax88179_178a.ko")

files = {str(p.relative_to(pkg)): p.read_bytes() for p in sorted(pkg.rglob("*")) if p.is_file()}
files["bin/app.jar"] = (built / "app.jar").read_bytes()
files["bin/busybox"] = (built / "busybox").read_bytes()
files["bin/look"] = (built / "look").read_bytes()
for soc in ("tcc803x", "tcc897x"):
    for m in MODULES:
        data = (built / soc / m).read_bytes()
        if VERMAGIC not in data or b"ethusb%d" not in data:
            sys.exit("%s/%s is not a head unit module" % (soc, m))
        files["modules/%s/%s" % (soc, m)] = data
for name, data in files.items():
    if name.endswith((".sh", ".data")) and b"\r" in data:
        sys.exit(name + " has Windows line ends")


def write(path, entries):
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        for name, data in sorted(entries.items(), key=lambda e: (e[0] != "NEMESIS.data", e[0])):
            i = zipfile.ZipInfo(name, (2026, 1, 1, 0, 0, 0))
            i.compress_type = zipfile.ZIP_DEFLATED
            i.external_attr = (0o755 if name.endswith((".sh", "busybox", "/look")) else 0o644) << 16
            z.writestr(i, data)


version = re.search(rb"^package-version=(\S+)", files["NEMESIS.data"], re.M).group(1).decode()
result.mkdir(parents=True, exist_ok=True)
inner = result / "usb.ethernet.zip"
write(inner, files)
stick = {"NEMESIS.data": b"[nemesis]\nversion=1.0\ntype=install\npath=packages/usb.ethernet.zip\n",
         "packages/usb.ethernet.zip": inner.read_bytes()}
write(result / ("gen5w-usb-ethernet-%s%s.zip" % (version, STAGE)), stick)
print(result / ("gen5w-usb-ethernet-%s%s.zip" % (version, STAGE)))
