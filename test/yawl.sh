# Beside YAWL USB Tether: part of guest.sh, after the car is set up. It is YAWL's own program with a phone on USB.
Y=/data/nemesis/apps/yawl.usb.tether
cat /properties > /dev/__properties__
iptables -P OUTPUT ACCEPT; iptables -S > /tmp/fw.before   # as in the car, where YAWL works without a rule of its own
$B ip rule del pref 32764; $B ip rule show > /tmp/rule.before   # the car has none there
insmod /gadgetfs.ko; $b mkdir -p /gadget; $b mount -t gadgetfs none /gadget
/bin/uev > /tmp/uev &
asks_phone() { # 0.2.5 enters everybody in several pieces if it has to
    for u in 0 1000 1013 10003 10005 10050 19999; do
        f=; while read -r i l h; do if [ $u -ge $l ] && [ $u -le $h ]; then f=$i; fi; done < /tmp/ndcmap
        [ "$f" = usbtether0 ] || { echo "$u: $f"; return 1; }
    done
}
ours() { sh $A/svc/ethernet.sh > /tmp/svc 2>&1 & svc=$!; }
mkdir -p /data/nemesis/logs/yawl.usb.tether; $b ln -s /data/nemesis/logs/yawl.usb.tether/tether.log /tmp/yawl
yawl() { sh $Y/svc/tether.sh >> /tmp/yawl 2>&1 & ysvc=$!; }
phone_in() { /bin/phone > /tmp/phone 2>&1 & phone=$!; }
phone_out() { kill -9 $phone; }
logs() { echo "- this package: $(cat $A/run/status)"; $b tail -15 /tmp/svc; echo "- YAWL: $(cat $Y/runtime/status)"; $b tail -25 /tmp/yawl; $b cat /tmp/phone; $B ip rule show; $B ip route show; cat /tmp/ndcmap; }
state() { for _ in $($b seq 1 ${2:-60}); do case $(cat $A/run/status 2>/dev/null) in "$1"*) return 0 ;; esac; sleep 1; done; logs; return 1; }
theirs() { for _ in $($b seq 1 ${2:-60}); do case $(cat $Y/runtime/status 2>/dev/null) in "$1"*) return 0 ;; esac; sleep 1; done; logs; return 1; }
by_phone() { via 203.0.113.9 usbtether0 && $b ping -c 2 -W 3 203.0.113.9; }
by_cable() { via 203.0.113.9 ethusb0 && by 10050 ethusb0; }
kia_by_modem() { by 10003 rmnet0 && return; iptables -t mangle -S; iptables -t nat -S; iptables -nvL NEM_GUARD; $B ip route show table 78; logs; return 1; }
soon() { n=$1; shift; for _ in $($b seq 1 $n); do "$@" && return 0; sleep 1; done; "$@"; logs; return 1; }
guarded() { [ "$(iptables -S NEM_GUARD | $b grep -c socket-exists)" = 1 ] && iptables -C OUTPUT -o rmnet+ -j NEM_GUARD; }
calm() { # nobody rewrites routes or rules for 70 s
    $b timeout 70 /system/bin/ip monitor route rule 2>/dev/null | $b grep -v Terminated > /tmp/monitor; $b head -20 /tmp/monitor; [ "$($b wc -l < /tmp/monitor)" -le ${1:-0} ]
}
echo > /tmp/hotspot; echo; echo "HOST: online"   # after an empty line: the kernel may have left one unfinished

# YAWL is there first after a restart, and this package has notes from before it
mkdir -p $A/run; echo "another" > $A/run/boot; echo "nemnone0 0 0" > $A/run/names; echo "ethusb0" > $A/run/up
yawl; sleep 3; phone_in
ok "restart: YAWL connects first" theirs "IPv4 active" 90
ours; sleep 15
ok "restart: its lookup entry is not touched" asks_phone
ok "restart: internet by it" by_phone
phone_out; kill -15 $ysvc; sleep 8; kill -15 $svc; sleep 6
ok "restart: nothing left of either" [ ! -s /tmp/ndcmap ]

ours; sleep 12
ok "alone: added apps' lookups lead nowhere" $b grep -q "nemnone0 10050 10050" /tmp/ndcmap
yawl; sleep 3; : > /tmp/uev
phone_in
ok "phone: YAWL connects, with the modem guard running" theirs "IPv4 active" 90
ok "phone: YAWL's Store route too" theirs "IPv4 active. Store route published" 20
ok "phone: internet by it" by_phone
ok "phone: YAWL has Android's lookups" asks_phone
no "phone: none of this package's is in the way" $b grep -qE "nemnone0|ethusb0" /tmp/ndcmap
ok "phone: the modem is still guarded" guarded
driver() { for d in /sys/bus/usb/devices/*:*; do if [ "$(cat ${d%:*}/idVendor)" = 18d1 ]; then $b basename "$($b readlink $d/driver)"; fi; done; }
ok "phone: this package's drivers left it alone" [ "$(echo $(driver))" = "usbfs usbfs" ]
ok "phone: and the car heard of it as usual" $b grep -q "^add@.*/usb[0-9]*/[0-9.-]*$" /tmp/uev
ok "phone: the page says who has the connection" state "No adapter. YAWL USB Tether is connected" 20
ok "phone: nobody fights over routes" calm
at_once() { t=$(cut_up); $b timeout 30 $b nc -w 20 192.0.2.1 53 < /dev/null > /dev/null 2>&1; t=$(($(cut_up) - t)); echo "$t s"; [ $t -le 3 ]; }
ok "phone: a lookup that still asks nowhere fails at once" at_once

insmod /cdc_ether.ko
echo "HOST: plug"
ok "cable as well: it goes first" state "Connected: " 90
sleep 5
ok "cable as well: internet by it" by_cable
ok "cable as well: the car's own software keeps its modem" kia_by_modem
sleep 35
ok "cable as well: nobody fights over routes" calm
ok "cable as well: still by it" by_cable
ok "cable as well: YAWL says that it waits" theirs "The phone is ready. Another connection is used first" 20
ok "cable as well: and the page is calm" [ "$($b grep -c ' Connected: ' /tmp/svc)" = 1 ]

echo "HOST: offline"
ok "garage: no internet on the cable, it stands by" state "Cable connected, but no internet on it" 150
ok "garage: internet by the phone" soon 30 by_phone
sleep 40
ok "garage: it stays so" calm
ok "garage: no lookup entry in YAWL's way" asks_phone
echo "HOST: online"
ok "out of the garage: the cable again" state "Connected: " 90
ok "out of the garage: internet by it" by_cable

echo "HOST: unplug"
ok "cable out: the phone takes over" soon 90 by_phone
ok "cable out: YAWL is connected" theirs "IPv4 active" 30
echo "HOST: offline"; sleep 1; echo "HOST: plug"
ok "cable without internet: it does not take the phone's place" state "Cable connected, but no internet on it" 60
ok "cable without internet: still the phone" by_phone
no "cable without internet: it never said Connected again" [ "$($b grep -c ' Connected: ' /tmp/svc)" -gt 2 ]
phone_out
ok "phone out: the cable is used, whatever it has" state "Connected: " 60
echo "HOST: online"

sleep 15
yawl_gone() { [ ! -d /sys/class/net/usbtether0 ] && ! $B ip rule show | grep -q "1770\|1771"; }
ok "phone out: YAWL is gone" soon 30 yawl_gone
ok "phone out: this package has its lookups back" soon 60 $b grep -q "ethusb0 10050 10050" /tmp/ndcmap
phone_in; sleep 45
ok "cable first, then a phone: the cable stays" by_cable
cat $Y/runtime/status; $b tail -12 /tmp/yawl
echo "HOST: unplug"
ok "then the cable goes: the phone takes over" soon 120 by_phone

kill -15 $svc; sleep 6
ok "this package stopped: YAWL goes on" by_phone
ours; sleep 15
ok "and started again beside it" by_phone
phone_out
no "the page never named the wrong package" $b grep "AA Tunnel" /tmp/svc
sh $A/bin/status.sh -v > /tmp/report 2>&1
ok "report: has YAWL's log" $b grep -A60 "^--- YAWL USB Tether" /tmp/report | $b grep -q "^package-version=0.2.5"
no "report: without a serial number" $b grep -i serial /tmp/report
ok "all out: the page says so" soon 30 grep -qx "No adapter" $A/run/status
ok "all out: internet on the modem" soon 30 via 203.0.113.5 rmnet0
ok "all out: added apps' lookups lead nowhere again" soon 60 $b grep -q "nemnone0 10050 10050" /tmp/ndcmap
modem_only_kia "all out"
kill -15 $ysvc $svc; sleep 8
(cd $A && sh $A/scripts/remove.sh)
$B ip rule show > /tmp/now; ok "uninstalled: rules as before" $b cmp /tmp/rule.before /tmp/now
main > /tmp/now; ok "uninstalled: routes as before" $b cmp /tmp/main.before /tmp/now
iptables -S > /tmp/now; ok "uninstalled: firewall as before" $b cmp /tmp/fw.before /tmp/now
$b dmesg | $b grep -iE 'oops|BUG|WARNING|unable to handle' > /tmp/out; ok "no kernel complaints" [ ! -s /tmp/out ]
