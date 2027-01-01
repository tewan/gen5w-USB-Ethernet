#!/bin/bash
# The emulator's root file system: mksh as /system/bin/sh, only the commands the head unit has, and stand-ins for Android's.
# usage: mkroot.sh <dir with armhf .debs> <package dir (installed layout)> <test driver .ko> <root dir>
set -e
debs=$1 pkg=$2 ko=$3 r=$4
rm -rf "$r"; mkdir -p "$r"/{run,proc,sys,dev,tmp,system/bin,system/xbin,bin,data/nemesis/apps,data/nemesis/logs/usb.ethernet}
t=$(mktemp -d)
for d in "$debs"/*.deb; do dpkg-deb -x "$d" "$t" 2>/dev/null; done
cp "$(find "$t" -name 'mksh*' -type f -size +100k | grep -v static | head -1)" "$r/system/bin/sh"
cp "$t"/usr/bin/busybox "$r/bin/busybox"
mkdir -p "$r/lib" "$r/usr/lib"
cp -r "$t/usr/lib/arm-linux-gnueabihf" "$r/usr/lib/"
rm -rf "$r"/usr/lib/arm-linux-gnueabihf/{gconv,perl*,audit}
cp "$(find "$t" -name 'ld-linux-armhf.so.3' -type f | head -1)" "$r/lib/ld-linux-armhf.so.3"
ln -s arm-linux-gnueabihf "$r/usr/lib/x" 2>/dev/null || true
cp "$(find "$t" -name xtables-legacy-multi -type f)" "$r/bin/iptables"
cp "$r/bin/iptables" "$r/bin/ip6tables"
cp "$(dirname "$debs")/as" "$(dirname "$debs")/uev" "$(dirname "$debs")/dnsd" "$(dirname "$debs")/phone" "$r/bin/"; cp "$(dirname "$debs")/gadgetfs/gadgetfs.ko" "$r/"
# toolbox: no head, tail, cut, tr, sed, awk, printf
for c in cat grep date mv rm rmdir mkdir ls chmod kill sleep insmod rmmod; do ln -s /bin/busybox "$r/system/bin/$c"; done
stub() { cat > "$r/system/bin/$1"; chmod 755 "$r/system/bin/$1"; }
stub getprop <<'S'
#!/system/bin/sh
case $1 in wrap.*) if [ -f "/tmp/prop.$1" ]; then cat "/tmp/prop.$1"; fi ;; ro.board.platform) echo tcc803x ;; sys.boot_completed) echo 1 ;; net.rmnet0.dns1) echo 100.77.12.3 ;; esac
S
stub log <<'S'
#!/system/bin/sh
exit 0
S
stub ndc <<'S'
#!/system/bin/sh
echo "$*" >> /tmp/ndc
m=/tmp/ndcmap; : >> $m
ok() { echo "200 0 Resolver command succeeded"; exit 0; }
bad() { echo "400 0 Resolver command failed (Invalid argument)"; exit 0; }
case $2 in
    setifaceforuidrange)
        [ $# = 5 ] || { echo "500 0 Wrong number of arguments"; exit 0; }
        while read -r i l h; do [ $4 -le $h ] && [ $5 -ge $l ] && bad; done < $m
        echo "$3 $4 $5" >> $m ;;
    clearifaceforuidrange)
        [ $# = 4 ] || { echo "500 0 Wrong number of arguments"; exit 0; }
        # as Android does it: the first that has either end in common
        f=; while read -r i l h; do if [ -z "$f" ] && { [ $l = $3 ] || [ $h = $4 ]; }; then f=1; else echo "$i $l $h"; fi; done < $m > $m.new
        mv $m.new $m; [ -n "$f" ] || bad ;;
esac
ok
S
stub nemesis <<'S'
#!/system/bin/sh
case $2.$4 in get.apps) cat /tmp/toggle 2>/dev/null || echo 0 ;; set.*) echo "$6" >> /tmp/status ;; esac
S
stub ip <<'S'
#!/system/bin/sh
LD_LIBRARY_PATH=/usr/lib/arm-linux-gnueabihf exec /bin/ip "$@"
S
stub iptables <<'S'
#!/system/bin/sh
LD_LIBRARY_PATH=/usr/lib/arm-linux-gnueabihf exec /bin/iptables "$@"
S
stub ip6tables <<'S'
#!/system/bin/sh
LD_LIBRARY_PATH=/usr/lib/arm-linux-gnueabihf exec /bin/ip6tables "$@"
S
stub pm <<'S'
#!/system/bin/sh
if [ "$3" = -3 ]; then echo package:com.added.app; echo package:com.added.system; exit; fi
for p in android com.hkmc.telematics com.hkmc.app com.android.providers.downloads com.nemesis.manager; do echo "package:$p"; done
echo package:com.hkmc.telematics.serviceapps
S
mkdir -p "$r/data/system" "$r/data/user/0"
cat > "$r/data/system/packages.list" <<'S'
com.added.app 10050 0 /data/data/com.added.app default 3003,1028
com.added.offline 10052 0 /data/data/o default none
com.added.running 10053 0 /data/data/r default 3003
com.hkmc.telematics.serviceplus 10054 0 /data/data/s default 3003
com.hkmc.telematics.serviceapps 10007 0 /data/data/t platform 3003
com.added.long.name.of.an.application 10055 0 /data/data/x default 3003
org.jellyfin.gen5w.debug 10051 0 /data/data/j default
com.nemesis.manager 10005 0 /data/data/com.nemesis.manager default
android 1000 0 /data/system platform
com.hkmc.app 10003 0 /data/data/com.hkmc.app platform
com.android.providers.downloads 10004 0 /data/data/d media
com.hkmc.telematics 10002 0 /data/data/com.hkmc.telematics platform
com.added.system 1000 0 /data/data/com.added.system platform
S
stub setprop <<'S'
#!/system/bin/sh
echo "$2" > "/tmp/prop.$1"
S
# says who it is and what it got. As an app it must be able to read the class
stub app_process <<'S'
#!/system/bin/sh
echo "uid $(/bin/busybox id -u) class $CLASSPATH args $*" >> /tmp/started.$(/bin/busybox id -u)
case "$*" in *" check")
    cat "$CLASSPATH" > /dev/null || exit 1
    if [ -f /tmp/check.fails ]; then echo "java.lang.NoSuchFieldException"; exit 1; fi; echo ok ;;
esac
S
stub dumpsys <<'S'
#!/system/bin/sh
exit 0
S
cp -r "$pkg" "$r/data/nemesis/apps/usb.ethernet"
# YAWL USB Tether as NEMESIS would install it, the settings it reads, and Android's memory of properties, which it reads as well
y=$r/data/nemesis/apps/yawl.usb.tether yawl=$(dirname "$debs")/yawl
cp -r "$yawl/src/package" "$y"; mkdir -p "$y/bin" "$r/data/nemesis/settings" "$r/data/nemesis/bin"
cp "$yawl/usb-tether" "$y/bin/"; cp "$r/bin/busybox" "$y/bin/udhcpc"; cp "$pkg/bin/busybox" "$y/bin/udhcpc"; cp /dev/null "$y/bin/usbmuxd"
printf 'enabled=1\nstore-route=1\niphone=0\n' > "$r/data/nemesis/settings/yawl.usb.tether"
y=$r/data/nemesis/apps/yawl.aa.tunnel; cp -r "$yawl/aa/package" "$y"; mkdir -p "$y/bin" "$r/data/data/com.yawl.aatunnel.hu/shared_prefs"
cp "$yawl/aa-tunnel" "$y/bin/yawl-aa-tunnel"
printf '<map>\n<boolean name="enabled" value="true" />\n</map>\n' > "$r/data/data/com.yawl.aatunnel.hu/shared_prefs/internet_link.xml"
cp "$(find "$t" -path '*bin/ip' -type f -size +100k | head -1)" "$r/bin/ip"; chmod 755 "$r/bin/ip"
python3 - "$r/properties" <<'P'
import struct, sys
data = b""
def part(name, prop=0, children=0):
    global data
    at = len(data)
    data += struct.pack("<B3x4I", len(name), prop, 0, 0, children) + name + b"\0"
    data += b"\0" * (-len(data) % 4)
    return at
part(b"", 0, 24); part(b"sys", 0, 48)
assert len(data) == 48, len(data)
at = part(b"boot_completed", 84)
assert len(data) == 84, len(data)
data += struct.pack("<I92s", 1 << 24, b"1") + b"sys.boot_completed\0"
open(sys.argv[1], "wb").write((struct.pack("<4I", len(data), 0, 0x504f5250, 0xfc6ed0ab) + b"\0" * 112 + data).ljust(131072, b"\0"))
P
find "$r/data/nemesis/apps" -type f -exec chmod 644 {} +   # an unzip may drop the modes
mkdir "$r/bin/rig"; cp "$pkg/bin/busybox" "$r/bin/rig/busybox"; chmod 755 "$r/bin/rig/busybox"; cp "$ko" "$r/cdc_ether.ko"; mkdir "$r/drivers"; cp "$(dirname "$debs")"/drivers/*.ko "$r/drivers/"
cat > "$r/init" <<'S'
#!/bin/busybox sh
/bin/busybox mount -t proc p /proc; /bin/busybox mount -t sysfs s /sys; /bin/busybox mount -t devtmpfs d /dev
/system/bin/sh /guest.sh </dev/null >/dev/console 2>&1
/bin/busybox sleep 1
/bin/busybox poweroff -f
S
chmod 755 "$r/init"; chmod 1777 "$r/tmp"
rm -rf "$t"
