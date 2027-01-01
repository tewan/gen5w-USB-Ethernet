#!/bin/bash
# Builds dist/gen5w-usb-ethernet-<version>.zip from source. Needs build/setup.sh once, or use Docker (README.md).
set -e
here=$(cd "$(dirname "$0")" && pwd)
work=${WORK:-$here/work}
mkdir -p "$work"
fetch() { # name, repository, tag, commit
    if [ ! -d "$work/$1" ]; then
        git -c advice.detachedHead=false clone -q --depth 1 -b "$3" "$2" "$work/$1.part"
        mv "$work/$1.part" "$work/$1"
    fi
    [ "$(git -C "$work/$1" rev-parse HEAD)" = "$4" ] || { echo "$1 is not the expected version"; exit 1; }
}
fetch linux https://github.com/gregkh/linux v3.18.24 b12403044336e7d567f309eb443aa9acf76380af
fetch r8152 https://github.com/wget/realtek-r8152-linux v2.22.1.20261021 48b2c2573525e20d5038a785ab62dab4be67b19f
fetch busybox https://github.com/mirror/busybox 1_36_1 1a64f6a20aaf6ea4dbba68bbfa8cc1ab7e5c57c4
for soc in tcc803x tcc897x; do
    echo "Drivers for $soc"
    bash "$here/build/drivers.sh" "$work/linux" "$work/r8152" $soc "$work/out/$soc" > "$work/$soc.log" 2>&1 ||
        { tail -30 "$work/$soc.log"; exit 1; }
done
echo "DHCP client"
bash "$here/build/busybox.sh" "$work/busybox" "$work/out/busybox"
arm-linux-gnueabi-gcc -Os -march=armv7-a -marm -nostdlib -static -ffreestanding -fno-stack-protector -Wl,--build-id=none -s \
    -o "$work/out/look" "$here/build/look.c"
echo "Part for apps"
bash "$here/build/app.sh" "$work/out/app.jar"
python3 "$here/build/package.py" "$here/pkg" "$work/out" "$here/dist"
