# Part of svc/ethernet.sh: beside YAWL USB Tether and YAWL AA Tunnel (github.com/alexkozler), which bring a phone's internet
# on an interface of their own, by USB or by Android Auto's Wi-Fi. Nothing of them is changed or stopped here.
# The order: the cable, if it has internet, then the phone, then the car as it was. This package's rules are asked first, so
# that comes by itself. What needs care:
#  - Android keeps one list of who looks names up where, and refuses an entry that overlaps another. YAWL enters everybody
#    in one piece. So this package's entries make room for it, as late as possible (names_on in svc/modem.sh).
#    USB Tether tries again and again: when its phone has sent something. AA Tunnel tries once and right away: so when
#    Android Auto runs, or an attempt has failed, and then it is asked to try again (bin/look).
#  - A cable without internet, as with a satellite dish in a garage, stands by: it keeps its address, for looking again,
#    and nothing else. Only with a phone there: without one there is nothing to make room for.
#  - YAWL shows NEMESIS Manager its own default route first. It may: what counts is the order of the rules.
USB=usbtether0 USB_RULE=17710
TUNNEL=enyawl0 TUNNEL_RULE=17690 TUNNEL_LOG=/data/nemesis/logs/yawl.aa.tunnel/internet.log

tunnel_waits() { # it listens on port 39831 while it is switched on and the car's Wi-Fi is up
    [ -d /data/nemesis/apps/yawl.aa.tunnel ] && grep -q ':9B97 [0-9A-F]*:0000 0A ' /proc/net/tcp
}
android_auto() { # a connection on one of its two ports, 5277 and 40515
    cat /proc/net/tcp /proc/net/tcp6 2>/dev/null | grep -qE ':(149D|9E43) [0-9A-F]*:[0-9A-F]* 01 |:[0-9A-F]* [0-9A-F]*:(149D|9E43) 01 '
}
phone_now() { # 0: none. 1: there is one, or may be at any moment. 2: the head unit's traffic has been given to it
    n=0
    if [ -d /sys/class/net/$USB ]; then
        rx=0
        read -r rx < /sys/class/net/$USB/statistics/rx_packets
        if [ "$rx" != 0 ]; then n=1; fi
    fi 2>/dev/null
    if [ -d /sys/class/net/$TUNNEL ]; then n=1
    elif [ $n = 0 ] && tunnel_waits; then
        # the log: for a tunnel that is set to other ports, or to any phone
        if android_auto || "$BB" tail -n 8 $TUNNEL_LOG 2>/dev/null | grep -q 'Network setup failed'; then n=1; fi
    fi
    if [ $n = 1 ] && ip rule show | grep -qE "^($USB_RULE|$TUNNEL_RULE):"; then n=2; fi
    echo $n
}
phone_name() { # or nothing, if it has just gone
    if [ -d /sys/class/net/$USB ]; then echo "YAWL USB Tether"
    elif [ -d /sys/class/net/$TUNNEL ]; then echo "YAWL AA Tunnel"; fi
}
phone_came() { # every second: USB Tether has its address, and wants the lookups next
    [ "$phone" = 0 ] && [ -d /sys/class/net/$USB ] || return
    rx=0
    read -r rx < /sys/class/net/$USB/statistics/rx_packets
    [ "$rx" != 0 ]
} 2>/dev/null
phones_link() { case $1 in $USB|$TUNNEL) return 0 ;; esac; return 1; }
ask_tunnel() { # three times at most, each after the last has had its chance
    [ $asks -gt 0 ] && [ "$phone" = 1 ] && [ -z "$applied" ] && [ "$names" = free ] || return
    asks=$((asks - 1))
    if [ ! -d /sys/class/net/$TUNNEL ] && tunnel_waits; then "$D/bin/look"; fi
}
cable_works() { # from the cable's own address, which its own rule sends there whoever has the rest
    for a in $DNS; do
        "$BB" timeout 5 "$BB" nc -s "$addr" -w 4 $a 443 -e /system/bin/sh -c "exit 0" >/dev/null 2>&1 && return 0
    done
    return 1
}
stand_by() { # how often the cable has to work before it is used
    net_down
    echo "$IF" > "$RUN/up"
    ip addr add "$addr/32" dev "$IF"
    ip route add "$net/$bits" dev "$IF" src "$addr" table $T
    ip route add default via "$gw" dev "$IF" src "$addr" table $T onlink
    ip rule add pref $P_OWN from "$addr" iif lo lookup $T
    aside=1 need=$1 tries=9 proven=
}
standing_by() { # true as long as it goes on
    [ -n "$aside" ] || return 1
    if [ "$(cat "$LEASE")" != "$lease" ] || [ "$(phone_now)" = 0 ]; then net_down; return 1; fi
    tries=$((tries + 1))
    if [ $tries -ge 10 ]; then
        tries=0
        if cable_works; then need=$((need - 1)) tries=7; fi
        if [ $need -le 0 ]; then proven=1; say "The cable has internet"; net_down; return 1; fi
        status "Cable connected, but no internet on it. Left to $(phone_name)"
    fi
    return 0
}
still_works() { # every 30 s while the cable is in use and a phone is there as well
    if [ "$(phone_now)" = 0 ] || cable_works || answers ${dns%% *}; then bad=0; return; fi
    bad=$((bad + 1))
    if [ $bad -ge 2 ]; then bad=0; stand_by 2; fi
}
