#!/bin/bash
# Archives of the exact third-party sources that build.sh used, to publish beside the installer.
# usage: sources.sh <result dir>
set -e
work=${WORK:-$(cd "$(dirname "$0")/.." && pwd)/work}
mkdir -p "$1"
for s in linux r8152 busybox; do
    git -C "$work/$s" archive --format=tar --prefix="$s/" HEAD | gzip -n > "$1/source-$s.tar.gz"
done
