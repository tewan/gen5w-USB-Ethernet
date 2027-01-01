# Part of svc/ethernet.sh: beside YAWL USB Tether (github.com/alexkozler/Gen5W-YAWL-USB-Tether), which brings a phone's
# internet on its own interface. Nothing of it is changed or stopped here. Its rules are asked after this package's, so
# the order comes by itself: the cable, if it has internet, then the phone, then the car as it was. What needs care:
#  - Android keeps one list of who looks names up where, and refuses an entry that overlaps another. YAWL enters everybody
#    in one piece. So once its phone has sent something, this package's entries make room (names_on in svc/modem.sh).
#  - A cable without internet, as with a satellite dish in a garage, stands by: it keeps its address, for looking again,
#    and nothing else. Only with a phone there: without one there is nothing to make room for.
#  - YAWL shows NEMESIS Manager its own default route first. It may: what counts is the order of the rules.
PHONE=usbtether0 PHONE_RULE=17710

phone_now() { # 0: none. 1: its phone has sent something. 2: the head unit's traffic has been given to it
    n=0
    if [ -d /sys/class/net/$PHONE ]; then
        rx=0
        read -r rx < /sys/class/net/$PHONE/statistics/rx_packets
        if [ "$rx" != 0 ]; then n=1; fi
        if ip rule show | grep -q "^$PHONE_RULE:"; then n=2; fi
    fi 2>/dev/null
    echo $n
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
        status "Cable connected, but no internet on it. Left to YAWL USB Tether"
    fi
    return 0
}
still_works() { # every 30 s while the cable is in use and a phone is there as well
    if [ "$(phone_now)" = 0 ] || cable_works || answers ${dns%% *}; then bad=0; return; fi
    bad=$((bad + 1))
    if [ $bad -ge 2 ]; then bad=0; stand_by 2; fi
}
