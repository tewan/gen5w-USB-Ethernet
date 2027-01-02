export PATH=/system/bin:/system/xbin
A=/data/nemesis/apps/usb.ethernet
B=/bin/rig/busybox   # the rig's own copy
b=/bin/busybox
read -r S < /scenario
ok() { d=$1; shift; if "$@" >/tmp/out 2>&1; then echo "PASS $d"; else echo "FAIL $d"; cat /tmp/out; fi; }
no() { d=$1; shift; if "$@" >/tmp/out 2>&1; then echo "FAIL $d"; cat /tmp/out; else echo "PASS $d"; fi; }
via() { $B ip route get $1 | tee_grep "dev $2 "; }
tee_grep() { x=$($b cat); echo "$x"; case "$x " in *"$1"*) return 0 ;; esac; return 1; }
wait_for() { for _ in $($b seq 1 $2); do grep -q "$1" $A/run/status 2>/dev/null && return 0; sleep 1; done; echo "status is: $(cat $A/run/status)"; cat /tmp/svc; return 1; }
get() { $b timeout 10 $b wget -q -O - "http://$1:8099/hello.txt"; }
main() { $B ip route show | grep -v ethusb; }   # the car's part of it
manager() { # the interface NEMESIS Manager sees: first default of the lowest metric in /proc/net/route
    while read -r i d _ _ _ _ m _; do [ "$d" = 00000000 ] && echo "$m $i"; done < /proc/net/route | $b sort -s -n -k1,1 | $b head -1 | tee_grep " $1 "; }
answer() { $B ip route get 192.168.0.50 from 203.0.113.9 iif rmnet0 2>&1 | tee_grep "dev wlan0 "; }
phone() { $B ip route get 203.0.113.9 from 192.168.0.50 iif wlan0 2>&1 | tee_grep "dev rmnet0 "; }

if [ $S = modes ]; then
    sh /modes.sh 0x0b95 0x1790 ax88179_178a
    sh /modes.sh 0x0bda 0x8153 r8152
    echo END; exit
fi
# ---- the car
$b ifconfig lo 127.0.0.1 up
mk() { $B ip link add dev "$1" type dummy 2>/dev/null || $b ip link add "$1" type dummy; $B ip link set dev $1 up; $B ip addr add $2 dev $1; }
for p in /sys/class/net/eth*; do if [ "$(cat $p/address)" = 02:00:00:00:00:50 ]; then $B ip link set dev ${p##*/} name wlan0; fi; done
for p in /sys/class/net/eth*; do $B ip link set dev ${p##*/} name rmnet0; done   # a second link that works: the modem
mk wlan0 192.168.0.1/24          # the CarPlay hotspot
mk eth0 192.168.0.123/24         # the car's own wired interface
$B ip link set dev rmnet0 up; $B ip addr add 100.77.12.34/24 dev rmnet0
$B ip route add default via 100.77.12.33 dev rmnet0
$B ip route add 198.51.100.7/32 dev rmnet0   # a host Android keeps on the modem (mobile_hipri)
for i in all default; do echo 1 > /proc/sys/net/ipv4/conf/$i/rp_filter; done
echo 1 > /proc/sys/net/ipv4/ip_forward
iptables -P INPUT DROP; iptables -P OUTPUT DROP; iptables -P FORWARD DROP   # the strictest stock firewall
iptables -A OUTPUT -o rmnet0 -j ACCEPT; iptables -A OUTPUT -o wlan0 -j ACCEPT; iptables -A OUTPUT -o lo -j ACCEPT; iptables -A INPUT -i lo -j ACCEPT
iptables -A INPUT -i rmnet0 -m state --state ESTABLISHED,RELATED -j ACCEPT
iptables -N NEM_WPP; iptables -A NEM_WPP -i wlan0 -s 192.168.0.0/24 -p tcp --dport 7000 -j ACCEPT; iptables -I INPUT 1 -j NEM_WPP
iptables -A FORWARD -i wlan0 -o rmnet0 -j ACCEPT
$B ip rule add pref 32764 from 100.99.0.0/16 lookup 61   # one of Android's, where the package also puts two
fw() { iptables -S; ip6tables -S; iptables -t mangle -S; iptables -t nat -S; }
main > /tmp/main.before; fw > /tmp/fw.before; cat /proc/sys/net/ipv4/conf/rmnet0/rp_filter > /tmp/rp.before; $B ip rule show > /tmp/rule.before

# ---- who goes where: as <uid> loads a page, and the link that carried it is the one that sent data
tx() { cat /sys/class/net/$1/statistics/tx_bytes 2>/dev/null || echo 0; }
by() { # uid, link
    m0=$(tx rmnet0); c0=$(tx ethusb0)
    x=$($b timeout 10 /bin/as $1 $b wget -q -O - http://203.0.113.5:8099/hello.txt 2>&1)
    m1=$(($(tx rmnet0) - m0)); c1=$(($(tx ethusb0) - c0))
    echo "uid $1: '$x' modem $m1 cable $c1"
    [ "$x" = hello-from-the-internet ] || return 1
    case $2 in rmnet0) [ $m1 -gt 200 ] && [ $c1 -lt 200 ] ;; ethusb0) [ $c1 -gt 200 ] && [ $m1 -lt 200 ] ;; esac
}
silent() { # uid: nothing at all leaves by the modem
    $b timeout 3 /bin/as $1 $b wget -q -O - http://203.0.113.5:8099/hello.txt >/dev/null 2>&1
    [ "$(iptables -nvxL NEM_GUARD | $b grep -c REJECT)" -gt 0 ] || return 1
    m0=$(tx rmnet0)
    for _ in 1 2 3; do $b timeout 1 /bin/as $1 $b wget -q -O - http://203.0.113.5:8099/hello.txt >/dev/null 2>&1; done
    m1=$(($(tx rmnet0) - m0)); echo "uid $1 sent $m1 bytes"; [ $m1 -lt 60 ]
}
cut_up() { read -r u _ < /proc/uptime; echo ${u%%.*}; }
modem_only_kia() {
    ok "$1: Kia's apps reach the internet by the modem" by 10003 rmnet0
    ok "$1: Android's system user too" by 1000 rmnet0
    ok "$1: an added app sends nothing by the modem" silent 10050
    ok "$1: NEMESIS Manager neither" silent 10005
    ok "$1: downloads for other apps neither" silent 10004
    ok "$1: root scripts neither" silent 0
    ok "$1: a media player neither" silent 1013
    ok "$1: added apps' lookups lead nowhere" $b grep -q "nemnone0 10050 10050" /tmp/ndcmap
    ok "$1: NEMESIS Manager's too" $b grep -q "nemnone0 10005 10005" /tmp/ndcmap
    no "$1: Jellyfin's DNS choice is left to its own package" $b grep -q " 10051 " /tmp/ndcmap
    ok "$1: the guard says it is complete" $b grep -qx "Only the car's own software may use it" $A/run/modem
}

if [ $S = yawl ] || [ $S = tunnel ]; then . /$S.sh; echo END; exit; fi
# ---- the real drivers, then the emulated adapter's
sh $A/scripts/check.sh; ok "install check accepts this platform" [ $? = 0 ]
# a network that lets no DNS through, whatever the machine under the emulator can reach
if [ $S = main ]; then for a in 1.1.1.1 8.8.8.8 192.168.8.3; do $B ip rule add pref 5 to $a lookup 99; done; $B ip route add default dev lo table 99; fi
sh $A/svc/ethernet.sh > /tmp/svc 2>&1 & svc=$!
sleep 9
for m in r8152 asix ax88179_178a; do ok "shipped driver $m.ko loads" [ -d /sys/module/$m ]; done
ok "waits without an adapter" wait_for "No adapter" 10
[ $S = main ] && { modem_only_kia "no adapter"; ok "names an added app it cannot tell apart" $b grep -q "com.added.system" /tmp/svc
    ok "phones on the hotspot cannot use the modem" iptables -C FORWARD -o rmnet+ -j NEM_GUARD_PASS
    ok "same rules for IPv6" ip6tables -C OUTPUT -o rmnet+ -j NEM_GUARD; }
insmod /cdc_ether.ko
/bin/uev > /tmp/uev & 
echo "HOST: plug"

case $S in
clash)
    ok "refuses a router on the car's own address" wait_for "is the car's own address" 60
    main > /tmp/now; ok "car's routes unchanged" $b cmp /tmp/main.before /tmp/now
    ok "the hotspot keeps its network" via 192.168.0.50 wlan0
    ok "internet still on the modem" via 203.0.113.5 rmnet0
    $B ip rule show > /tmp/now; ok "no rules left" $b cmp /tmp/rule.before /tmp/now
    echo END; exit ;;
esac

ok "gets an address by DHCP" wait_for "Connected: " 60
cat $A/run/status
ok "adapter is ethusb0" [ -d /sys/class/net/ethusb0 ]
usb=$(for v in /sys/bus/usb/devices/*/idVendor; do if [ "$(cat $v)" = 0525 ]; then v=${v%/*}; $b printf "/dev/bus/usb/%03d/%03d" $(cat $v/busnum) $(cat $v/devnum); fi; done)
ok "the adapter's place in usbfs is $usb" [ -c "$usb" ]
no "adapter hidden from usbfs phone probing" $b dd if=$usb of=/dev/null bs=18 count=1
ok "internet goes out by the cable" via 203.0.113.5 ethusb0
ok "a page loads over it (firewall set to drop)" get 203.0.113.5
$b cat /tmp/out
ok "the CarPlay hotspot's phones stay on wlan0" via 192.168.0.50 wlan0
ok "Kia's host route stays on the modem" via 198.51.100.7 rmnet0
from_modem() { $B ip route get 203.0.113.5 from 100.77.12.34 2>&1 | tee_grep "dev rmnet0 "; }
ok "sockets on the modem's address stay on it" from_modem
ok "a phone's own internet is routed as before" phone
ok "answers to a phone's own internet pass" answer
ok "NEMESIS Manager sees the cable, not the modem" manager ethusb0
main > /tmp/now; ok "car's own routes untouched" $b cmp /tmp/main.before /tmp/now
ok "IPv6 is off on the cable only" [ "$(cat /proc/sys/net/ipv6/conf/ethusb0/disable_ipv6)$(cat /proc/sys/net/ipv6/conf/wlan0/disable_ipv6)" = 10 ]
ok "the adapter's network is announced" $b grep -q "^add@.*/net/" /tmp/uev
no "but not that a USB device was plugged in" $b grep "^add@.*/usb[0-9]*/[0-9.-]*$" /tmp/uev
no "nor its interfaces" $b grep "^add@.*/usb[0-9]*/[0-9.-]*/[0-9:.-]*$" /tmp/uev
last_dns() { for _ in $($b seq 1 50); do [ "$($b grep "setifdns ethusb0" /tmp/ndc | $b tail -1)" = "resolver setifdns ethusb0  $1" ] && return; sleep 1; done; $b grep "setifdns ethusb0" /tmp/ndc | $b tail -3; return 1; }
if [ $S = main ]; then
    ok "nobody answers: public DNS and the router's" last_dns "1.1.1.1 8.8.8.8 192.168.8.3"
    ok "and the page says so" wait_for "no answer from the internet" 30
    $B ip addr add 192.168.8.3/32 dev lo; /bin/dnsd 192.168.8.3 &
    ok "a router that blocks public DNS: its own" last_dns "192.168.8.3"
    $B ip addr add 1.1.1.1/32 dev lo; /bin/dnsd 1.1.1.1 &
    ok "public DNS as soon as it answers, not the router's" last_dns "1.1.1.1 8.8.8.8"
    for _ in 1 2 3; do $B ip rule del pref 5; done; $B ip route flush table 99
fi
ok "DNS handed to Android" $b grep -q "resolver setdefaultif ethusb0" /tmp/ndc
ok "wireless.projection's firewall chain is still first" [ "$(iptables -S INPUT | $b sed -n 2p)" = "-A INPUT -j NEM_WPP" ]
[ $S = overlap ] && { sh $A/bin/status.sh; $B ip rule show; $B ip route show table 77; echo END; exit; }

ok "own firewall chain is in" iptables -C INPUT -j NEM_USBETH
$b nc -l -p 5555 >/dev/null 2>&1 &
ok "wired network reachable" get 192.168.8.1
sleep 5
ok "cable: Kia's apps stay on the modem" by 10003 rmnet0
ok "cable: Android's system user too" by 1000 rmnet0
for u in 10050 10005 10004 0 1013; do ok "cable: user $u goes by the cable" by $u ethusb0; done
ok "cable: Kia's lookups go to the modem's DNS" $b grep -q "rmnet0 10002 10003" /tmp/ndcmap
ok "cable: added apps' lookups are tied to the cable" $b grep -q "ethusb0 10050 10050" /tmp/ndcmap
ok "cable: NEMESIS Manager's too" $b grep -q "ethusb0 10005 10005" /tmp/ndcmap
no "cable: no lookup is still sent nowhere" $b grep -q nemnone0 /tmp/ndcmap
ok "cable: that server is reached by the modem" via 100.77.12.3 rmnet0
sent() { # link, uid, address: a connection attempt leaves by this link
    a0=$(tx $1); $b timeout 3 /bin/as $2 $b wget -q -O - http://$3/ >/dev/null 2>&1; a1=$(($(tx $1) - a0)); echo "$a1 bytes by $1"; [ $a1 -gt 0 ]
}
ok "cable: CarPlay's user still reaches the phone on wlan0" sent wlan0 1000 192.168.0.50:7000
ok "cable: Android's DNS process reaches the modem's server" sent rmnet0 0 100.77.12.3:53
$b httpd -p 1.1.1.1:443 -h /tmp
sh $A/bin/status.sh -v > /tmp/report 2>&1; $b grep -A6 "can it get out" /tmp/report
ok "report: an added app gets out" $b grep -q "^com.added.app (10050): yes" /tmp/report
iptables -I OUTPUT 1 -d 1.1.1.1 -m owner --uid-owner 10050 -j REJECT
sh $A/bin/status.sh -v > /tmp/report 2>&1
ok "report: a firewall that stops just that app shows" $b grep -q "^com.added.app (10050): NO" /tmp/report
ok "report: and only that one" $b grep -q "^root (0): yes" /tmp/report
iptables -D OUTPUT -d 1.1.1.1 -m owner --uid-owner 10050 -j REJECT
sh $A/scripts/report.sh; cat /data/nemesis/logs/usb.ethernet/usb-ethernet.log
echo "--- status"; sh $A/bin/status.sh

$B ip link set dev ethusb0 down; $B ip link set dev ethusb0 name usb0; $B ip link set dev usb0 up
ok "another driver has the adapter: the page says so" wait_for "Another driver has the adapter (usb0, cdc_ether)" 20
m0=$(tx rmnet0); for _ in 1 2 3; do $b timeout 1 $b nslookup github.com 203.0.113.5 >/dev/null 2>&1; done
ok "no cable: a root program's DNS question to a strange server does not leave by the modem" [ $(($(tx rmnet0) - m0)) -lt 60 ]
m0=$(tx rmnet0); $b timeout 1 $b nslookup github.com 100.77.12.3 >/dev/null 2>&1
ok "no cable: Android's to the modem's own server does" [ $(($(tx rmnet0) - m0)) -gt 40 ]
$B ip link set dev usb0 down; $B ip link set dev usb0 name ethusb0; $B ip link set dev ethusb0 up
ok "and back" wait_for "Connected: " 60
echo "HOST: unplug"
ok "notices the adapter is gone" wait_for "No adapter" 20
no "unplugging is not announced either" $b grep "^remove@.*/usb[0-9]*/[0-9.-]*$" /tmp/uev
echo "HOST: mouse"; sleep 4
ok "any other USB device is announced as usual" $b grep -q "^add@.*/usb[0-9]*/[0-9.-]*$" /tmp/uev
ok "internet back on the modem" via 203.0.113.5 rmnet0
ok "NEMESIS Manager sees the modem again" manager rmnet0
$B ip rule show > /tmp/now; ok "rules gone" $b cmp /tmp/rule.before /tmp/now
ok "DNS back on the modem" [ "$($b grep setdefaultif /tmp/ndc | $b tail -1)" = "resolver setdefaultif rmnet0" ]
modem_only_kia "unplugged"
$b ip link add wlan1 type dummy; $B ip link set dev wlan1 up; $B ip addr add 10.9.9.2/24 dev wlan1
$B ip route prepend default via 10.9.9.1 dev wlan1
sleep 10
no "the car's own Wi-Fi: lookups are left to it" $b grep -q nemnone0 /tmp/ndcmap
ok "the car's own Wi-Fi: an added app sends nothing by the modem" silent 10050
ok "the car's own Wi-Fi: the guard says it is complete" $b grep -qx "Only the car's own software may use it" $A/run/modem
$B ip link del wlan1; sleep 10
ok "Wi-Fi gone: added apps' lookups lead nowhere again" $b grep -q "nemnone0 10050 10050" /tmp/ndcmap
echo "HOST: plug"
( while ! $B ip route show | $b grep -q "^default.*ethusb0"; do $b usleep 200000; done; cat /tmp/ndcmap > /tmp/ndcmap.seen ) &
ok "reconnects when plugged in again" wait_for "Connected: " 60
sleep 3; ok "NEMESIS Manager's lookups were on the cable before it could see the cable" $b grep -q "ethusb0 10005 10005" /tmp/ndcmap.seen
t=$(cut_up); $b timeout 30 $b nc -w 20 192.0.2.1 53 </dev/null >/dev/null 2>&1; t=$(($(cut_up) - t)); echo "$t s"
ok "a lookup that still asks nowhere fails at once" [ $t -le 3 ]
ok "page loads again" get 203.0.113.5

# Android puts its own DNS and routes back
: > /tmp/ndc
$B ip rule del pref 7720; iptables -D INPUT -j NEM_USBETH
# and the modem reconnects, with its default route in front
$B ip route del default dev rmnet0; $B ip route prepend default via 100.77.12.33 dev rmnet0
iptables -F NEM_GUARD; iptables -t mangle -D OUTPUT -o ethusb+ -j NEM_KIA
for _ in $($b seq 1 90); do manager ethusb0 > /dev/null && break; sleep 1; done; sleep 15
ok "puts back the modem guard" iptables -C NEM_GUARD -m owner --socket-exists -j REJECT
ok "Kia's apps are back on the modem" by 10003 rmnet0
cat /tmp/svc
ok "the cable's default route is first again" manager ethusb0
ok "a phone's own internet still as before" phone
ok "puts back a rule that went missing" via 203.0.113.5 ethusb0
ok "puts back its firewall chain" iptables -C INPUT -j NEM_USBETH
ok "repeats DNS" $b grep -q "setdefaultif ethusb0" /tmp/ndc

# the way NEMESIS stops it: TERM, 0.2 s, KILL
kill -15 $svc; $b usleep 200000; kill -9 $svc 2>/dev/null
sleep 5
$B ip rule show > /tmp/now; ok "stopped: rules gone" $b cmp /tmp/rule.before /tmp/now
ok "stopped: DNS choices gone" [ ! -s /tmp/ndcmap ]
ok "stopped: rp_filter as before" $b cmp /tmp/rp.before /proc/sys/net/ipv4/conf/rmnet0/rp_filter
main > /tmp/now; ok "stopped: car's routes as before" $b cmp /tmp/main.before /tmp/now
fw | $b grep -v NEM_GUARD > /tmp/now; ok "stopped: firewall as before" $b cmp /tmp/fw.before /tmp/now
ok "stopped: the modem is still guarded" silent 10050
ok "stopped: Kia's apps still reach the internet" by 10003 rmnet0
running() { for p in /proc/[0-9]*/cmdline; do case $($b tr "\000" " " < $p 2>/dev/null) in *busybox*tr*) ;; *$1*) echo $p; return 0 ;; esac; done; return 1; }
no "stopped: DHCP client gone" running udhcpc
ok "app compatibility is off by default" [ -z "$($b ls /tmp | $b grep '^prop')" ]

# ---- app compatibility
props() { for f in /tmp/prop.wrap.*; do [ -s "$f" ] && [ -n "$(cat "$f")" ] && echo "${f#/tmp/prop.wrap.}"; done; }
set_for() { for _ in $($b seq 1 60); do [ -f $A/run/apps ] && break; sleep 1; done; cat $A/run/apps; echo "set for: $(props)"; [ "$(echo $(props))" = "$1" ]; }
umask 077
echo 1 > /tmp/toggle; chmod 644 /tmp/toggle
/bin/as 10053 $b sleep 400 & helper=$!
sh $A/svc/ethernet.sh > /tmp/svc 2>&1 & svc=$!
ok "apps: only added ones that use the internet, do not run yet, and share no name with the car's" set_for "com.added.app com.added.long.name.of.an."
ok "apps: the check ran as the app itself" $b grep -q "^uid 10050 class /data/gen5w.eth/app.jar args /system/bin gen5w.ethernet.Front check" /tmp/started.10050
$b rm -f /tmp/started.10050
start() { /bin/as 10050 $(cat /tmp/prop.wrap.com.added.app) /system/bin/app_process /system/bin --application "--nice-name=com.added.app" "$@"; cat /tmp/started.10050; }
start com.android.internal.os.WrapperInit 41 19 android.app.ActivityThread > /dev/null
ok "apps: Android's way to start one gets the class in front" $b grep -qx "uid 10050 class /data/gen5w.eth/app.jar args /system/bin --application --nice-name=com.added.app gen5w.ethernet.Front 41 19 android.app.ActivityThread" /tmp/started.10050
start com.example.Other 1 > /dev/null
ok "apps: anything else is started as it is" $b grep -qx "uid 10050 class  args /system/bin --application --nice-name=com.added.app com.example.Other 1" /tmp/started.10050
ok "apps: and the connection is up as before" wait_for "Connected: " 60
kill -15 $svc; sleep 3; kill $helper
echo 0 > /tmp/toggle
sh $A/svc/ethernet.sh > /tmp/svc 2>&1 & svc=$!
sleep 9
ok "apps: switched off, nothing is left" [ -z "$(props)" ]
kill -15 $svc; sleep 3
echo 1 > /tmp/toggle; echo > /tmp/check.fails; chmod 644 /tmp/check.fails; rm -f $A/run/apps
sh $A/svc/ethernet.sh > /tmp/svc 2>&1 & svc=$!
ok "apps: where the check fails, none is touched" set_for ""
ok "apps: and the page says so" $b grep -q "^Off: does not work on this head unit" $A/run/apps
kill -15 $svc; sleep 3
rm -f /tmp/check.fails
sh $A/svc/ethernet.sh > /tmp/svc 2>&1 & svc=$!
ok "starts again" wait_for "Connected: " 60
sh $A/scripts/report.sh; $b grep -A12 "app compatibility" /data/nemesis/logs/usb.ethernet/usb-ethernet.log | $b tail -14
kill -15 $svc; sleep 1
(cd $A && sh $A/scripts/remove.sh); ok "uninstall hook succeeds" [ $? = 0 ]
ok "apps: uninstalled, no property and no file left" [ -z "$(props)$($b ls -d /data/gen5w.eth 2>/dev/null)" ]
no "drivers unloaded" [ -d /sys/module/r8152 ]
fw > /tmp/now; ok "uninstalled: firewall as before" $b cmp /tmp/fw.before /tmp/now
$B ip rule show > /tmp/now; ok "uninstalled: rules gone" $b cmp /tmp/rule.before /tmp/now
$b dmesg | $b grep -iE 'oops|BUG|WARNING|unable to handle' > /tmp/out; ok "no kernel complaints" [ ! -s /tmp/out ]
cat /tmp/svc
echo END
