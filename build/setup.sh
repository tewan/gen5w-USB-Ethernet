#!/bin/bash
# Installs the build tools on Ubuntu 24.04 (a PC, WSL or the Dockerfile here). Run as root.
# The head unit's kernel is from 2015 and needs a compiler of its time, which Ubuntu 16.04's archive still has.
set -e
cat > /etc/apt/sources.list.d/xenial.list <<'L'
deb [signed-by=/usr/share/keyrings/ubuntu-archive-keyring.gpg] http://archive.ubuntu.com/ubuntu xenial main universe
L
printf 'Package: *\nPin: release n=xenial\nPin-Priority: 100\n' > /etc/apt/preferences.d/xenial
apt-get update
apt-get install -y --no-install-recommends git ca-certificates make gcc libc6-dev bc kmod python3 bzip2 \
    gcc-4.9-arm-linux-gnueabi gcc-arm-linux-gnueabi libc6-dev-armel-cross \
    openjdk-21-jdk-headless dalvik-exchange
