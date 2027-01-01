# Beside YAWL AA Tunnel: part of guest.sh, after the car is set up. It is the tunnel's own service, and the phone is
# test/tunnel-phone.py on the car's Wi-Fi, 192.168.0.50.
Y=/data/nemesis/apps/yawl.aa.tunnel
mkdir -p /data/nemesis/logs/yawl.aa.tunnel
L=/data/nemesis/logs/yawl.aa.tunnel/internet.log
iptables -P OUTPUT ACCEPT; iptables -P INPUT ACCEPT; iptables -S > /tmp/fw.before
$B ip rule del pref 32764; $B ip rule show > /tmp/rule.before   # the car has none there
# 0.3.4 copies the main table with "ip route add", which refuses a second route to one network. The car has an address on eth0
# only with its debugging option on
$B ip addr flush dev eth0; main > /tmp/main.before
ours() { sh $A/svc/ethernet.sh > /tmp/svc 2>&1 & svc=$!; }
tunnel() { sh $Y/svc/internet.sh >> $L 2>&1 & ysvc=$!; }
auto_on() { $b sleep 2000 | $b nc 192.168.0.50 5277 > /dev/null 2>&1 & sleep 1; $A/bin/look; }   # the tunnel's app says so, in the car
logs() { echo "- this package: $(cat $A/run/status)"; $b tail -15 /tmp/svc; echo "- tunnel:"; $b tail -30 $L; $B ip rule show; $B ip route show; cat /tmp/ndcmap; grep -E "9B97|149D" /proc/net/tcp; }
state() { for _ in $($b seq 1 ${2:-60}); do case $(cat $A/run/status 2>/dev/null) in "$1"*) return 0 ;; esac; sleep 1; done; logs; return 1; }
by_tunnel() { via 203.0.113.77 enyawl0 && $b timeout 8 $b nslookup github.com 203.0.113.77; }
by_cable() { via 203.0.113.77 ethusb0 && by 10050 ethusb0; }
soon() { n=$1; shift; for _ in $($b seq 1 $n); do "$@" && return 0; sleep 1; done; "$@"; logs; return 1; }
guarded() { [ "$(iptables -S NEM_GUARD | $b grep -c socket-exists)" = 1 ] && iptables -C OUTPUT -o rmnet+ -j NEM_GUARD; }
calm() { $b timeout 70 /system/bin/ip monitor route rule 2>/dev/null | $b grep -v Terminated > /tmp/monitor; $b head -20 /tmp/monitor; [ ! -s /tmp/monitor ]; }
echo; echo "HOST: online"; insmod /cdc_ether.ko

ours; sleep 12
tunnel; sleep 6
ok "waiting: the tunnel listens" $b grep -q ":9B97 .* 0A " /proc/net/tcp
ok "waiting: added apps' lookups still lead nowhere" $b grep -q "nemnone0 10050 10050" /tmp/ndcmap
auto_on
ok "Android Auto: internet by the tunnel" soon 40 by_tunnel
ok "Android Auto: the tunnel has Android's lookups" $b grep -qx "enyawl0 0 19999" /tmp/ndcmap
no "Android Auto: none of this package's is in the way" $b grep -qE "nemnone0|ethusb0" /tmp/ndcmap
ok "Android Auto: the modem is still guarded" guarded
ok "Android Auto: NEMESIS Manager sees the tunnel" soon 20 manager enyawl0
ok "Android Auto: the page says who has the connection" state "No adapter. YAWL AA Tunnel is connected" 20
ok "Android Auto: nobody fights over routes" calm

echo "HOST: plug"
ok "cable as well: it goes first" state "Connected: " 90
sleep 5
ok "cable as well: internet by it" by_cable
ok "cable as well: the car's own software keeps its modem" by 10003 rmnet0
sleep 35
ok "cable as well: nobody fights over routes" calm
ok "cable as well: still by it, and the tunnel is kept" by_cable
ok "cable as well: the tunnel has not ended" [ -d /sys/class/net/enyawl0 ]
ok "cable as well: and the page is calm" [ "$($b grep -c ' Connected: ' /tmp/svc)" = 1 ]
echo "HOST: offline"
ok "garage: no internet on the cable, it stands by" state "Cable connected, but no internet on it. Left to YAWL AA Tunnel" 150
ok "garage: internet by the tunnel" soon 30 by_tunnel
echo "HOST: online"
ok "out of the garage: the cable again" state "Connected: " 90
ok "out of the garage: internet by it" soon 20 by_cable
echo "HOST: unplug"
ok "cable out: the tunnel has it at once" soon 30 by_tunnel

# the cable first: then the tunnel's only attempt fails
kill -15 $ysvc; sleep 8
echo "HOST: plug"
ok "cable first: connected" state "Connected: " 60
tunnel; sleep 5; $A/bin/look; sleep 10
ok "cable first: the tunnel gives up" $b grep -q "Network setup failed" $L
ok "cable first: the cable is not disturbed" by_cable
echo "HOST: unplug"
ok "then the cable goes: the tunnel is asked again, and takes over" soon 60 by_tunnel
ok "then the cable goes: it was not asked more than that" [ "$($b grep -c "linked with" $L)" -le 5 ]

$b killall nc; kill -15 $ysvc; sleep 8
ok "tunnel gone: added apps' lookups lead nowhere again" soon 60 $b grep -q "nemnone0 10050 10050" /tmp/ndcmap
ok "tunnel gone: internet on the modem" via 203.0.113.5 rmnet0
modem_only_kia "tunnel gone"
kill -15 $svc; sleep 6
(cd $A && sh $A/scripts/remove.sh)
$B ip rule show > /tmp/now; ok "uninstalled: rules as before" $b cmp /tmp/rule.before /tmp/now
main > /tmp/now; ok "uninstalled: routes as before" $b cmp /tmp/main.before /tmp/now
iptables -S > /tmp/now; ok "uninstalled: firewall as before" $b cmp /tmp/fw.before /tmp/now
$b dmesg | $b grep -iE 'oops|BUG|WARNING|unable to handle' > /tmp/out; ok "no kernel complaints" [ ! -s /tmp/out ]
