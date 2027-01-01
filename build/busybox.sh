#!/bin/bash
# A small static busybox: DHCP client and ip, nothing else. The head unit's own ip is too old for the rule we need.
# usage: busybox.sh <busybox source> <output file>
set -e
src=$(cd "$1" && pwd) out=$2
cd "$src"
make -s mrproper
make -s allnoconfig >/dev/null
for o in STATIC LFS LONG_OPTS UDHCPC IP IPCALC SETUIDGID TIMEOUT FIND TAIL FEATURE_FANCY_TAIL TR NSLOOKUP FEATURE_NSLOOKUP_BIG FEATURE_NSLOOKUP_LONG_OPTIONS NC NC_EXTRA NC_110_COMPAT FEATURE_IP_ADDRESS FEATURE_IP_LINK FEATURE_IP_ROUTE FEATURE_IP_RULE FEATURE_IPCALC_LONG_OPTIONS \
    FEATURE_IPCALC_FANCY FEATURE_FANCY_ECHO; do
    sed -i "s/^# CONFIG_$o is not set/CONFIG_$o=y/" .config
done
yes "" 2>/dev/null | make -s oldconfig >/dev/null
make -s -j"$(nproc)" ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- EXTRA_CFLAGS="-march=armv7-a -mfloat-abi=soft -mthumb" >/dev/null 2>"${TMPDIR:-/tmp}/busybox.log" ||
    { tail -30 "${TMPDIR:-/tmp}/busybox.log"; exit 1; }
install -m 755 busybox "$out"
