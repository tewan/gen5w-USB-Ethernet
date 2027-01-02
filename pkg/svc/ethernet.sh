#!/system/bin/sh
# Internet through a USB Ethernet adapter, beside the car's own networks.
#
# The adapter is ethusb0. It gets its address by DHCP and its own routing table (77). Whatever has a specific
# route in the car's main table (the CarPlay hotspot on wlan0, the car's internal eth0, Kia's own hosts on the
# modem) keeps it, and only what would have used the default route goes out through the cable.
# The main table gets one line, a default route by the cable in front of the car's own. No traffic depends on
# it: NEMESIS Manager looks there to tell a cable from the modem, so its store works with "Use built-in modem
# for network services" off. Table 78 keeps the car's own default for what still needs it (phones on the hotspot).
# Unplugged, all of it goes away and the car is as it was.
#   ethernet.sh        keep the connection up (the service)
#   ethernet.sh down [keep]   take everything out, or all but the modem guard
export PATH=/system/bin:/system/xbin
D=${0%/*}/..
RUN=$D/run
BB=$D/bin/busybox
export LEASE=$RUN/lease
T=77 CAR=78
P_DNS=7708 P_MAIN=7710 P_KIA=7711 P_MODEM=7712 P_OWN=7716 P_HOTSPOT=7717 P_WIRED=7720
P_LAST=32764 # shortly before the main table's own rule, after any of Android's. Not 32765: YAWL USB Tether needs that
CH=NEM_USBETH
DNS="1.1.1.1 8.8.8.8" # for everything on the cable. The router's own only where it lets neither of these through
IPT=iptables
. "$D/svc/modem.sh"
. "$D/svc/apps.sh"
. "$D/svc/yawl.sh"

say() { echo "$(date '+%m-%d %H:%M:%S') $*"; log -t USB-ETH "$*"; }
ip() { "$BB" ip "$@"; }
status() { # shown on the package's page; written only when it changes
    [ "$1" = "$shown" ] && return
    shown=$1
    say "$1"
    echo "$1" > "$RUN/status"
    nemesis setting set --quiet usb.ethernet status "$1" >/dev/null 2>&1
}
# 4.4's iptables takes no lock and says "Try again" when netd writes at the same moment
ipt() {
    for _ in 1 2 3 4 5 6; do
        err=$($IPT "$@" 2>&1) && return 0
        case $err in *"Try again"*) ;; *) break ;; esac
    done
    refused="$IPT $*: $err"
    return 1
}

dhcp_stop() {
    if [ -f "$RUN/dhcp.pid" ]; then
        read -r p < "$RUN/dhcp.pid"
        # the number may belong to something else by now
        if grep -q udhcpc "/proc/$p/cmdline" 2>/dev/null; then kill "$p"; fi
    fi
    rm -f "$RUN/dhcp.pid" "$LEASE"
}
dhcp_start() {
    dhcp_stop
    proven=
    "$BB" udhcpc -f -i "$IF" -s "$D/scripts/lease.sh" -x hostname:car -t 4 -T 3 -A 10 >/dev/null 2>&1 &
    echo $! > "$RUN/dhcp.pid"
}

rules_off() {
    for p in $P_MODEM $((P_MODEM + 1)) $((P_MODEM + 2)) $((P_MODEM + 3)) $P_MAIN $P_OWN $P_HOTSPOT $P_WIRED; do
        while ip rule del pref $p 2>/dev/null; do :; done
    done
    # by table: Android may have rules of its own with this number
    if ip rule show | grep -q "^$P_LAST:.*lookup $CAR"; then
        ip rule del pref $P_LAST lookup $CAR
        ip rule del pref $P_LAST lookup main
    fi
    ip route flush table $T 2>/dev/null
    ip route flush table $CAR 2>/dev/null
}
modem() { # "<address> <its table>" for each modem link: what the car sends from there stays there
    for m in /sys/class/net/rmnet*; do
        m=${m##*/}
        ip -4 -o addr show dev $m 2>/dev/null | while read -r _ _ _ a _; do
            t=
            [ "$m" = "${car#* }" ] && t=$CAR
            for x in 60 61; do
                if ip route show table $x 2>/dev/null | grep -q "^default .*dev $m "; then t=$x; fi
            done
            if [ -n "$t" ]; then echo "${a%%/*} $t"; fi
        done
    done
}
car_default() { # "<gateway or -> <interface>" of the car's own default route
    ip route show | while read -r k v g d i _; do
        [ "$k" = default ] || continue
        if [ "$v" = dev ]; then i=$g g=-; fi
        phones_link "$i" && continue
        case $i in ethusb*) ;; *) echo "$g $i"; break ;; esac
    done
}
first_default() { # is the cable's default route still the first, but for a phone's?
    ip route show | {
        while read -r k v g _ i _; do
            [ "$k" = default ] || continue
            if [ "$v" = dev ]; then i=$g; fi
            phones_link "$i" || break
        done
        [ "$i" = "$IF" ]
    }
}
rules_on() {
    if [ -n "$car" ]; then
        g=${car% *} i=${car#* }
        if [ "$g" = - ]; then ip route add default dev "$i" table $CAR
        else ip route add default via "$g" dev "$i" table $CAR onlink; fi
    fi
    n=0
    print -r -- "$modem" | while read -r a t; do
        [ -n "$a" ] && [ $n -lt 4 ] || continue
        ip rule add pref $((P_MODEM + n)) from "$a" lookup "$t"
        n=$((n + 1))
    done
    # iif lo: only what the head unit sends itself. What passes through it (a phone on the hotspot) comes to
    # P_LAST: as in the main table, but with the car's own default route.
    ip rule add pref $P_MAIN iif lo lookup main suppress_prefixlength 0
    ip rule add pref $P_LAST lookup main suppress_prefixlength 0
    ip rule add pref $P_LAST lookup $CAR
    # first the cable's own address, which may be in the hotspot's range
    ip rule add pref $P_OWN from "$addr" iif lo lookup $T
    # Also answers to those phones, which the kernel checks against the way back
    hot=$(ip -4 -o addr show dev wlan0 2>/dev/null | { read -r _ _ _ a _; echo "$a"; })
    if [ -n "$hot" ]; then ip rule add pref $P_HOTSPOT from "$hot" iif lo lookup $CAR; fi
    ip rule add pref $P_WIRED iif lo lookup $T
}

firewall_ok() {
    iptables -C INPUT -j $CH 2>/dev/null && iptables -C OUTPUT -o ethusb+ -j ACCEPT 2>/dev/null &&
        iptables -C FORWARD -j $CH 2>/dev/null
}
firewall_off() {
    for c in INPUT FORWARD; do while iptables -D $c -j $CH 2>/dev/null; do :; done; done
    while iptables -D OUTPUT -o ethusb+ -j ACCEPT 2>/dev/null; do :; done
    iptables -F $CH 2>/dev/null
    iptables -X $CH 2>/dev/null
}
firewall_on() { # out: everything. In: answers, ping and DHCP, nothing that somebody on the wire starts.
    firewall_off
    ipt -N $CH
    ipt -A $CH -i ethusb+ -m state --state ESTABLISHED,RELATED -j ACCEPT
    ipt -A $CH -i ethusb+ -p icmp -j ACCEPT
    ipt -A $CH -i ethusb+ -p udp --sport 67 --dport 68 -j ACCEPT
    ipt -A $CH -i ethusb+ -j DROP
    ipt -I OUTPUT 1 -o ethusb+ -j ACCEPT
    ipt -I FORWARD 1 -j $CH
    # wireless.projection wants its own chain (the CarPlay ports) to be first, or it rebuilds it
    at=1
    if iptables -S INPUT 2>/dev/null | { while read -r a _ _ j _; do [ "$a" = -A ] && break; done; [ "$j" = NEM_WPP ]; }; then at=2; fi
    ipt -I INPUT $at -j $CH
}

dns_on() { # Android's network service can point DNS back at the modem, so this is repeated
    ndc resolver setifdns "$IF" "" $dns >/dev/null 2>&1
    ndc resolver setdefaultif "$IF" >/dev/null 2>&1
}
answers() { "$BB" timeout 3 "$BB" nslookup -type=a github.com "$1" >/dev/null 2>&1; }
dns_pick() { # until one was found, again every 30 s: a router that has just started may need a while
    [ "$picked" = 1 ] && return
    was=$dns picked=1 note=
    if answers ${DNS% *}; then dns=$DNS
    elif answers ${DNS#* }; then dns=${DNS#* }
    else
        picked=0 dns=
        for a in $lan; do if answers "$a"; then dns=$a; break; fi; done
        if [ -z "$dns" ]; then dns="$DNS $lan" note=", but no answer from the internet"; fi
    fi
    if [ "$dns" != "$was" ]; then dns_on; ndc resolver flushif "$IF" >/dev/null 2>&1; say "DNS: $dns$note"; fi
    status "Connected: $addr$note"
}
dns_off() {
    ndc resolver flushif "$1" >/dev/null 2>&1
    back=$(ip route show | while read -r k _ _ d i _; do
        if [ "$k" = default ] && [ "$d" = dev ] && ! phones_link "$i"; then echo "$i"; break; fi
    done)
    if [ -z "$back" ]; then
        for m in rmnet0 rmnet1; do
            if ip -4 addr show dev $m 2>/dev/null | grep -q 'inet '; then back=$m; break; fi
        done
    fi
    if [ -n "$back" ]; then ndc resolver setdefaultif "$back" >/dev/null 2>&1
    else ndc resolver flushdefaultif >/dev/null 2>&1; fi
}

net_down() {
    applied= gone= aside= fresh= state=stale
    [ -f "$RUN/up" ] || return
    read -r gone < "$RUN/up"
    kia_off
    if [ -n "$kia" ]; then names_on; fi # before lookups go back to the modem
    ip route del default dev "$gone" 2>/dev/null
    rules_off
    dns_off "$gone"
    ip -4 addr flush dev "$gone" 2>/dev/null
    rm -f "$RUN/up"
}
down() {
    dhcp_stop
    names_off
    net_down
    kia_off
    rules_off
    firewall_off
    if [ "$1" != keep ]; then apps_off; guard_off; fi
}

in_car() { # is $1 an address of the car itself, on another network?
    ip -4 -o addr show | while read -r _ i _ a _; do
        [ "$i" != "$IF" ] && [ "${a%%/*}" = "$1" ] && echo "$i"
    done
}
net_up() { # from the lease
    read -r addr bits gw lan < "$LEASE" || return
    if [ -z "$gw" ]; then net_down; status "No internet: the router gave no gateway"; return; fi
    for a in $gw $addr; do
        i=$(in_car $a)
        if [ -n "$i" ]; then
            net_down
            status "Not connected: $a is the car's own address ($i). Give the router another range, such as 192.168.8.x"
            return
        fi
    done
    net=$("$BB" ipcalc -n "$addr/$bits")
    net=${net#NETWORK=}
    # a phone is in use: first see whether the cable has any internet
    if [ -z "$applied" ] && [ -z "$proven" ] && [ "$(phone_now)" = 2 ]; then stand_by 1; return; fi
    car=$(car_default)
    modem=$(modem)
    now="$addr/$bits $gw $lan $modem $car $(ip -4 -o addr show dev wlan0 2>/dev/null)"
    if [ "$now" != "$applied" ]; then
        net_down
        echo "$IF" > "$RUN/up"
        # /32: no route for the wired network enters the main table, even when it overlaps the hotspot's
        ip addr add "$addr/32" dev "$IF"
        rules_on
        ip route add "$net/$bits" dev "$IF" src "$addr" table $T
        ip route add default via "$gw" dev "$IF" src "$addr" table $T onlink ||
            { net_down; status "No internet: cannot use gateway $gw"; return; }
        dns="$DNS $lan" picked=0 note= fresh=1
        dns_on
        applied=$now
    elif ! ip rule show | grep -q "^$P_WIRED:" || ! first_default; then
        applied=
        return
    fi
    [ -n "$fresh" ] || status "Connected: $addr$note" # else when all is in place, by dns_pick
}

find_adapter() {
    IF=
    for p in /sys/class/net/ethusb*; do
        if [ -d "$p" ]; then IF=${p##*/}; return; fi
    done
}
taken() { # a USB network adapter that is there, but not as ours: "<interface>, <driver>"
    for p in /sys/class/net/*; do
        [ -f "$p/device/uevent" ] || continue
        usb= drv=
        while IFS='=' read -r k v; do
            case $k in DRIVER) drv=$v ;; PRODUCT) usb=$v ;; esac
        done < "$p/device/uevent"
        case ${p##*/} in wlan*|rmnet*) continue ;; esac
        if [ -n "$usb" ]; then echo "${p##*/}, $drv"; return; fi
    done
}
watch() { # what is on the screen, and said in Android's log, in the seconds after the adapter came: for the report
    [ "$watch" -gt 0 ] || return
    watch=$((watch - 1))
    # aside and with a limit: Android may be busy, and the connection must not wait for a report
    look_at $watch >> "$RUN/plugged" &
}
look_at() {
    "$BB" timeout 10 dumpsys window windows 2>/dev/null | grep -E 'mCurrentFocus|Window #'
    if [ $1 = 0 ]; then
        "$BB" timeout 20 logcat -d -v time -b main -b system -b events 2>/dev/null | grep -iE '[^s]usb|vold|popup|dialog|toast|not.support|unsupport|am_create|am_resume' |
            grep -viE 'serial|ssid|StatusBar.Network'
    fi
}
uptime() { read -r u _ < /proc/uptime; u=${u%%.*}; }

keep() {
    find_adapter
    if [ -z "$IF" ]; then
        if [ -n "$last" ]; then dhcp_stop; net_down; last=; fi
        other=$(taken)
        if [ -n "$other" ]; then status "Another driver has the adapter ($other). Unplug it and plug it in again, or send the report"
        elif [ "$phone" = 2 ] && [ -n "$(phone_name)" ]; then status "No adapter. $(phone_name) is connected"
        else status "No adapter"; fi
        return
    fi
    read -r index < "/sys/class/net/$IF/ifindex" || return
    if [ "$last" != "$IF $index" ]; then # new, or plugged in again
        dhcp_stop; net_down
        echo 1 > "/proc/sys/net/ipv6/conf/$IF/disable_ipv6" # CarPlay runs over IPv6: keep it off this link
        ip link set dev "$IF" up || return
        last="$IF $index" slow=0 watch=4
        rm -f "$RUN/plugged"
    fi
    carrier=0
    read -r carrier < "/sys/class/net/$IF/carrier" 2>/dev/null
    if [ "$carrier" != 1 ]; then
        dhcp_stop; net_down
        status "Adapter found, no cable or the router is off"
        return
    fi
    uptime
    # the unit sleeps without a restart: after a long gap the lease may belong to somebody else
    if [ $((u - seen)) -gt 60 ] && [ "$seen" != 0 ]; then dhcp_stop; net_down; fi
    seen=$u
    if [ ! -f "$RUN/dhcp.pid" ] || { read -r p < "$RUN/dhcp.pid"; [ ! -d "/proc/$p" ]; }; then dhcp_start; fi
    if [ ! -f "$LEASE" ]; then
        net_down
        status "Cable connected, waiting for an address"
        return
    fi
    standing_by && return
    slow=$((slow + 1))
    if [ -z "$applied" ] || [ "$(cat "$LEASE")" != "$lease" ] || [ $slow -ge 10 ]; then
        lease=$(cat "$LEASE") slow=0
        firewall_ok || firewall_on
        net_up
        if [ -n "$applied" ]; then
            dns_on
            if [ -n "$fresh" ]; then
                # NEMESIS Manager looks names up the moment it sees this route. By then it has to ask by the cable
                guard
                ip route prepend default via "$gw" dev "$IF" src "$addr" onlink
                fresh=
            fi
            dns_pick
            still_works
        fi
    fi
}

new_boot() { # what an earlier start of the head unit noted here went with it: nothing of that is to be taken back
    read -r boot < /proc/sys/kernel/random/boot_id || return
    [ "$(cat "$RUN/boot" 2>/dev/null)" = "$boot" ] && return
    rm -f "$RUN"/names* "$RUN/up" "$RUN/rp" "$RUN/dhcp.pid" "$LEASE"
    echo "$boot" > "$RUN/boot"
}

mkdir -p "$RUN"
new_boot
chmod 755 "$BB" "$D/bin/look" "$D/scripts/lease.sh"
if [ "$1" = down ]; then down "$2"; rm -f "$RUN/status" "$RUN/modem"; exit 0; fi

# NEMESIS gives a stopping service 0.2 s, so the clean-up goes on without it. The guard stays until the package is removed.
trap 'sh "$0" down keep >/dev/null 2>&1 & exit 0' TERM INT
soc=$(getprop ro.board.platform)
# Before Android is up, so that the drivers are there first when it starts asking USB devices for Android Auto
for m in r8152 asix ax88179_178a; do
    if [ ! -d /sys/module/$m ] && ! insmod "$D/modules/$soc/$m.ko"; then say "Driver $m did not load"; fi
done
# iptables before this can cost netd a rule at boot
while [ "$(getprop sys.boot_completed)" != 1 ]; do sleep 2 & wait $!; done
sleep 5 & wait $!
down keep # what a killed service left, but not the guard: that only gets replaced
shown= last= applied= lease= watch=0 seen=0 slow=0 dns= picked=0 note= turns=0
aside= proven= bad=0 phone=0 again=0 asks=0 way= fresh=
helped=$(nemesis setting get usb.ethernet apps)
[ "$helped" = 1 ] || apps_off
kia= others= apps_for=none state=start look=0 names= asked= guard_shown= car= nameservers=
say "Started on $soc"
while :; do
    keep
    guard
    ask_tunnel
    apps
    watch
    for _ in 1 2 3; do sleep 1 & wait $!; phone_came && break; done
done
