#!/system/bin/sh
# What the package's button shows, and the first thing to read when something is off.
D=${0%/*}/..
if [ -f "$D/run/status" ]; then cat "$D/run/status"; else echo "The service is not running"; fi
if [ -f "$D/run/modem" ]; then echo "Modem: $(cat "$D/run/modem")"; fi
for p in /sys/class/net/ethusb*; do
    [ -d "$p" ] || continue
    i=${p##*/}
    read -r rx < "$p/statistics/rx_bytes"
    read -r tx < "$p/statistics/tx_bytes"
    echo "$i: received $((rx / 1024)) KB, sent $((tx / 1024)) KB"
done
if [ "$1" = -v ]; then
    B=$D/bin/busybox
    if [ -f "$D/run/up" ]; then # only with the cable: these must not go by the modem
    echo "--- can it get out (firewall and routes, by a connection to 1.1.1.1 as that user)"
    try() { # name, user
        if "$B" timeout 6 "$B" setuidgid "$2:3003" "$B" nc -w 4 1.1.1.1 443 -e /system/bin/sh -c "exit 0" >/dev/null 2>&1
        then echo "$1 ($2): yes"; else echo "$1 ($2): NO"; fi
    }
    third=" $(pm list packages -3 2>/dev/null | while read -r l; do print -rn -- "${l#package:} "; done)com.nemesis.manager "
    try root 0
    while read -r n u _ _ _ g _; do
        [ "$u" -ge 10000 ] || continue
        case $third in *" $n "*) ;; *) continue ;; esac
        case ",$g," in *,3003,*) try "$n" "$u" ;; esac
    done < /data/system/packages.list
    for s in 1.1.1.1 8.8.8.8 $(while read -r _ _ _ l; do echo "$l"; done < "$D/run/lease"); do
        if "$B" timeout 4 "$B" nslookup -type=a github.com "$s" >/dev/null 2>&1; then echo "DNS $s: answers"; else echo "DNS $s: NO answer"; fi
    done
    fi
    echo "--- firewall, all rules"; iptables -S; iptables -t mangle -S; iptables -t nat -S
    echo "--- adapters"; for d in /sys/bus/usb/devices/*/idVendor; do
        [ -f "$d" ] || continue
        read -r v < "$d"; read -r p < "${d%idVendor}idProduct"; echo "usb $v:$p"
    done
    echo "--- drivers loaded"; cat /proc/modules
    echo "--- network interfaces and their drivers"; for p in /sys/class/net/*; do
        echo "${p##*/}: $(grep -E '^(DRIVER|PRODUCT)=' "$p/device/uevent" 2>/dev/null | while read -r l; do print -rn -- "$l "; done)"
    done
    echo "--- programs that may handle networks"; for p in /proc/[0-9]*/cmdline; do
        c=$("$B" tr '\000' ' ' 2>/dev/null < "$p")
        case $c in *dhcp*|*tether*|*usbmux*|*ethernet*|*usbnet*|/data/nemesis/apps/*|*sh\ /data/nemesis/apps/*) echo "$c" ;; esac
    done
    echo "--- NEMESIS packages"; for f in /data/nemesis/apps/*/NEMESIS.data; do
        f=${f%/*}; echo "${f##*/} $(grep '^package-version' "$f/NEMESIS.data"), drivers: $("$B" find "$f/" -name '*.ko' 2>/dev/null | while read -r l; do print -rn -- "${l##*/} "; done)"
    done
    echo "--- addresses"; "$D/bin/busybox" ip -4 -o addr show
    echo "--- rules"; "$D/bin/busybox" ip rule show
    echo "--- main"; "$D/bin/busybox" ip route show
    echo "--- wired"; "$D/bin/busybox" ip route show table 77
    echo "--- modem guard (packets, bytes, rule)"; iptables -nvxL NEM_GUARD; ip6tables -nvxL NEM_GUARD
    iptables -t mangle -nvxL NEM_KIA
    echo "DNS by user:"; if [ -f "$D/run/names" ]; then cat "$D/run/names"; fi
    echo "servers: $(getprop net.dns1) $(getprop net.rmnet0.dns1)"
    echo "added apps with a system user:"; pm list packages -3 | while read -r l; do
        while read -r n u _; do
            if [ "$n" = "${l#package:}" ] && [ "$u" -lt 10000 ]; then echo "$n $u"; fi
        done < /data/system/packages.list
    done
    echo "--- YAWL USB Tether"; if [ -d /data/nemesis/apps/yawl.usb.tether ]; then
        grep '^package-version' /data/nemesis/apps/yawl.usb.tether/NEMESIS.data; cat /data/nemesis/apps/yawl.usb.tether/runtime/status
        for t in 200 201 202; do echo "table $t"; "$D/bin/busybox" ip route show table $t; done
        "$B" tail -n 40 /data/nemesis/logs/yawl.usb.tether/tether.log | grep -viE 'serial|udid' # a report may be posted
    fi
    echo "--- YAWL AA Tunnel"; if [ -d /data/nemesis/apps/yawl.aa.tunnel ]; then
        grep '^package-version' /data/nemesis/apps/yawl.aa.tunnel/NEMESIS.data
        for t in 197 198; do echo "table $t"; "$D/bin/busybox" ip route show table $t; done
        "$B" tail -n 40 /data/nemesis/logs/yawl.aa.tunnel/internet.log
    fi
    echo "--- tables 60 and 61"; for t in 60 61; do "$D/bin/busybox" ip route show table $t; done
    echo "--- app compatibility: $(nemesis setting get usb.ethernet apps)"
    for f in apps apps.check; do if [ -f "$D/run/$f" ]; then cat "$D/run/$f"; fi; done
    getprop | grep '^\[wrap\.'; ls -l /data/gen5w.eth
    logcat -d -v time -s USB-ETH AndroidRuntime:W dalvikvm:E 2>/dev/null | grep -E 'USB-ETH|gen5w|wrap' | grep -v 'I/USB-ETH'
    echo "--- after the adapter was plugged in"; if [ -f "$D/run/plugged" ]; then cat "$D/run/plugged"; fi
    echo "--- Android"; dumpsys connectivity 2>/dev/null | grep -iE 'active network|state: CONNECTED'
fi
