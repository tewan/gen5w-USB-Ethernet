#!/bin/bash
# Installs dist/usb.ethernet.zip on an emulated head unit and tries three routers. Run test/setup.sh once first, as root.
here=$(cd "$(dirname "$0")" && pwd) w=${WORK:-$here/work}/test bad=0
rm -rf "$w/pkg"; mkdir -p "$w/pkg" "$w/www"
python3 -m zipfile -e "$here/dist/usb.ethernet.zip" "$w/pkg" || exit 1
echo hello-from-the-internet > "$w/www/hello.txt"
ip addr add 203.0.113.5/32 dev lo 2>/dev/null   # "a site on the internet"
(cd "$w/www" && exec python3 -m http.server 8099 --bind 0.0.0.0 >/dev/null 2>&1) & web=$!
try() {
    echo "== $1"
    bash "$here/test/mkroot.sh" "$w/debs" "$w/pkg" "$w/cdc/cdc_ether.ko" "$w/root"
    bash "$here/test/run.sh" "$w/zImage" "$w/root" "$w/log" "$3" "$4" "$2" 2>/dev/null || bad=1
}
try "a normal router, unplugging, stopping, uninstalling" main 192.168.8.0/24 192.168.8.1
try "a router in the CarPlay hotspot's range" overlap 192.168.0.0/24 192.168.0.254
try "a router on the car's own address" clash 192.168.0.0/24 192.168.0.1
try "adapters with a generic way to work" modes 192.168.8.0/24 192.168.8.1
for a in 1.1.1.1 8.8.8.8; do ip addr add $a/32 dev lo; done
try "beside YAWL USB Tether" yawl 192.168.8.0/24 192.168.8.1
try "beside YAWL AA Tunnel" tunnel 192.168.8.0/24 192.168.8.1
for a in 1.1.1.1 8.8.8.8; do ip addr del $a/32 dev lo; done
kill $web; ip addr del 203.0.113.5/32 dev lo 2>/dev/null
[ $bad = 0 ] && echo "All passed" || echo "FAILED, see $w/log"
exit $bad
