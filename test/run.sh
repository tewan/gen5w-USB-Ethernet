#!/bin/bash
# Boots Linux 3.18.24 on an emulated ARM board with the package and stand-ins for the car's side, and runs test/guest.sh.
# usage: run.sh <zImage> <rootfs dir> <out dir> <net> <gateway> <scenario>
set -e
here=$(cd "$(dirname "$0")" && pwd)
z=$1 root=$2 out=$3 net=$4 gw=$5 name=$6
mkdir -p "$out"
cp "$here/guest.sh" "$here/modes.sh" "$here/yawl.sh" "$here/tunnel.sh" "$root/"
echo "$name" > "$root/scenario"
(cd "$root" && find . | cpio -o -H newc --quiet | gzip -1) > "$out/$name.cpio.gz"
log=$out/$name.log mon=$out/$name.mon
rm -f "$log" "$mon"
nd="user,id=n0,net=$net,host=$gw,dhcpstart=${gw%.*}.23,dns=${gw%.*}.3,ipv6=off"
wifi=
if [ "$name" = tunnel ]; then # a phone on the car's Wi-Fi: what the guest sends to 192.168.0.50 arrives here
    wifi="-netdev user,id=w0,net=192.168.0.0/24,host=192.168.0.50,ipv6=off -device virtio-net-pci,netdev=w0,romfile=,mac=02:00:00:00:00:50"
    python3 "$here/tunnel-phone.py" & tphone=$!; trap 'kill $tphone' EXIT
fi
timeout 1200 qemu-system-arm -M virt,highmem=off,gic-version=2 -cpu cortex-a15 -smp 2 -m 512 -nographic \
    -kernel "$z" -initrd "$out/$name.cpio.gz" -append "console=ttyAMA0 rdinit=/init panic=-1 loglevel=5" -no-reboot \
    -device pci-ohci,id=usbh -netdev "$nd" \
    -netdev user,id=m0,net=100.77.12.0/24,host=100.77.12.33,ipv6=off -device virtio-net-pci,netdev=m0,romfile= $wifi \
    -monitor "unix:$mon,server,nowait" -serial "file:$log" &
q=$!
say() { python3 - "$mon" "$1" <<'PY'
import socket, sys, time
s = socket.socket(socket.AF_UNIX); s.connect(sys.argv[1]); time.sleep(.3)
s.sendall((sys.argv[2] + "\n").encode()); time.sleep(.5); s.recv(65536)
PY
}
done_n=0
# the internet behind the cable, for scenarios that turn it off and on
internet() { [ -z "$inet" ] || { kill $inet; inet=; }; if [ "$1" = on ]; then python3 "$here/internet.py" & inet=$!; fi; }
inet=
while kill -0 $q 2>/dev/null; do
    n=$(grep -ac '^HOST: ' "$log" 2>/dev/null || true)
    while [ "${n:-0}" -gt $done_n ]; do
        done_n=$((done_n + 1))
        case $(grep -a '^HOST: ' "$log" | sed -n "${done_n}p" | tr -d '\r') in
            *offline) internet off ;;
            *online) internet on ;;
            *mouse) say "device_add usb-mouse,id=mouse,bus=usbh.0" ;;
            *unplug) say "device_del nic" ;;
            *plug) say "device_add usb-net,netdev=n0,id=nic,bus=usbh.0" ;;
        esac
    done
    sleep 0.3
done
internet off
grep -aE '^(PASS|FAIL|END)' "$log" | tr -d '\r'
grep -aq '^END' "$log" && ! grep -aq '^FAIL' "$log"
