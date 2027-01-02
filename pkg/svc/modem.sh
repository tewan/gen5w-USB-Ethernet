# Part of svc/ethernet.sh: keeps everything but the car's own software off its modem.
#
# Who may use the modem: Android's own system users, and the apps that came with the car. Everything else is
# refused there: apps added later, NEMESIS Manager (it sits in /system/app, so it is left out by name), scripts
# that run as root, players and downloads that work for other apps, and phones on the hotspot. A new app needs no
# new rule, because the list says who may, not who may not.
# With the cable in, the car's own software still goes by the modem, with the modem's DNS, as Kia set it up.
#
# DNS: Android 4.4 looks names up in one root process for everybody, so the firewall cannot tell who asked. Android
# can give each user another "interface" for lookups, though: the cable for everybody else, and without the cable one
# that leads nowhere. But only while lookups would go by the modem: on the car's own Wi-Fi they are left as they are.
GUARD=NEM_GUARD PASS=NEM_GUARD_PASS ASK=NEM_GUARD_DNS KIA=NEM_KIA
MARK=0x4b1a
SIM="rmnet ccmni pdp ppp wwan"  # what a modem's interface may be called
# An interface and its DNS server that exist nowhere. The address is refused on every link: a lookup that began without a
# connection goes on asking there, and once there is one, it would wait for most of a minute.
NODNS=nemnone0 DEAD=192.0.2.1 DEAD6=2001:db8::1
SYSTEM="1000 1001 1021"         # system, radio, gps

users() { # sets kia and others: user ranges that may and may not
    packages=" $(pm list packages -s 2>/dev/null | while read -r l; do print -rn -- "${l#package:} "; done)"
    case $packages in *" android "*) ;; *) return 1 ;; esac
    good=" " bad=" " added=" "
    listed=$(cat /data/system/packages.list)
    while read -r name uid _; do
        case $packages in
            *" $name "*)
                case $name in
                    com.nemesis.*|com.android.browser|com.android.providers.downloads|com.android.providers.media)
                        bad="$bad$uid "
                        case $added in *" $uid "*) ;; *) added="$added$uid " ;; esac ;;
                    *) good="$good$uid " ;;
                esac ;;
            *)
                bad="$bad$uid "
                # Jellyfin's package sets its own DNS choice, and stops working if somebody else did
                case $name in org.jellyfin.*) ;; *)
                    if [ "$uid" -ge 10000 ]; then case $added in *" $uid "*) ;; *) added="$added$uid " ;; esac; fi ;;
                esac
                # shares a system user with Kia's software: no rule can tell them apart
                if [ "$uid" -lt 10000 ]; then say "Cannot keep $name off the modem: it runs as the car's own user $uid"; fi ;;
        esac
    done < /data/system/packages.list
    kia=$SYSTEM others="0 1013 2000$added" from= u=10000
    while [ $u -le 10999 ]; do
        ok=0
        case $good in *" $u "*) case $bad in *" $u "*) ;; *) ok=1 ;; esac ;; esac
        if [ $ok = 1 ] && [ -z "$from" ]; then
            from=$u
        elif [ $ok = 0 ] && [ -n "$from" ]; then
            kia="$kia $from-$((u - 1))" from=
        fi
        u=$((u + 1))
    done
    # the same for a second Android user, if the car has one
    k=$kia o=$others
    for d in /data/user/*; do
        n=${d##*/}
        case $n in 0|*[!0-9]*) continue ;; esac
        for r in $k; do kia="$kia $((n * 100000 + ${r%-*}))-$((n * 100000 + ${r#*-}))"; done
        for r in $o; do others="$others $((n * 100000 + ${r%-*}))-$((n * 100000 + ${r#*-}))"; done
    done
}

dead() { if [ $IPT = iptables ]; then echo $DEAD; else echo $DEAD6; fi; }
guard_off() {
    for IPT in iptables ip6tables; do
        for s in $SIM; do
            while $IPT -D OUTPUT -o $s+ -j $GUARD 2>/dev/null; do :; done
            while $IPT -D FORWARD -o $s+ -j $PASS 2>/dev/null; do :; done
        done
        while $IPT -D OUTPUT -d $(dead) -j $GUARD 2>/dev/null; do :; done
        for c in $GUARD $PASS $ASK; do $IPT -F $c 2>/dev/null; $IPT -X $c 2>/dev/null; done
    done
    IPT=iptables
}
guard_count() { # rules in the chain, and ways into it
    $IPT -S 2>/dev/null | { n=0 j=0; while read -r l; do
        case $l in "-A $GUARD "*|"-A $PASS "*) n=$((n + 1)) ;; "-A OUTPUT "*"-j $GUARD"|"-A FORWARD "*"-j $PASS") j=$((j + 1)) ;; esac
    done; echo "$n $j"; }
}
lookups() { # where the modem's own DNS servers are. Android gives each a route of its own, like a few of Kia's hosts
    {
        for m in /sys/class/net/rmnet*; do
            for k in dns1 dns2; do getprop "net.${m##*/}.$k"; done
        done
        ip route show | while read -r a _ _ _ i _; do case $i in rmnet*) echo "$a" ;; esac; done
    } | {
        l=" "
        while read -r a; do
            case $a in ""|0.0.0.0|*[!0-9.]*) continue ;; esac
            case $l in *" $a "*) ;; *) l="$l$a " ;; esac
        done
        echo $l
    }
}
asks_on() { # Android's lookups are root's: only to those, so that no other root program gets out
    ipt -A $ASK -j REJECT # new rules go in front of it, and the old ones go after that: no moment without
    n=1
    for a in $asked; do ipt -I $ASK $n -d "$a" -j RETURN; n=$((n + 1)); done
    while $IPT -D $ASK $((n + 1)) 2>/dev/null; do :; done
}
asks_ok() { set -- $asked; [ "$(iptables -S $ASK 2>/dev/null | grep -c '^-A')" = $(($# + 1)) ]; }
guard_want() { set -- $kia; echo "$(($# + 9)) 11"; }
guard_ok() {
    for IPT in iptables ip6tables; do
        if [ "$(guard_count)" != "$(guard_want)" ]; then IPT=iptables; return 1; fi
    done
    IPT=iptables
}
guard_on() {
    for IPT in iptables ip6tables; do
        $IPT -N $GUARD 2>/dev/null
        $IPT -N $PASS 2>/dev/null
        $IPT -N $ASK 2>/dev/null
        if [ $IPT = iptables ]; then asks_on; else ipt -F $ASK; ipt -A $ASK -j REJECT; fi
        # what passes through has no user here, and the kernel refuses rules that ask
        ipt -F $PASS
        ipt -A $PASS -j REJECT
        ipt -F $GUARD
        ipt -A $GUARD -j REJECT # closed while the rest is written
        ipt -A $GUARD -d $(dead) -j REJECT
        # RETURN and not ACCEPT: the car's own firewall still has its say
        for u in $kia; do ipt -A $GUARD -m owner --uid-owner "$u" -j RETURN; done
        for p in udp tcp; do
            ipt -A $GUARD -p $p --dport 53 -m owner --uid-owner 0 -j $ASK # refuses all but the modem's own servers
            ipt -A $GUARD -p $p --dport 53 -m owner --uid-owner 0 -j RETURN
        done
        ipt -A $GUARD -m owner --socket-exists -j REJECT
        ipt -A $GUARD -m state --state ESTABLISHED -j RETURN # the kernel's own closing packets have no user
        ipt -A $GUARD -j REJECT
        ipt -D $GUARD 1
        while $IPT -D OUTPUT -d $(dead) -j $GUARD 2>/dev/null; do :; done
        ipt -I OUTPUT 1 -d $(dead) -j $GUARD
        for s in $SIM; do
            while $IPT -D OUTPUT -o $s+ -j $GUARD 2>/dev/null; do :; done
            while $IPT -D FORWARD -o $s+ -j $PASS 2>/dev/null; do :; done
            ipt -I OUTPUT 1 -o $s+ -j $GUARD
            ipt -I FORWARD 1 -o $s+ -j $PASS
        done
    done
    IPT=iptables
}

servers() { # the modem's DNS servers
    m=${car#* }
    for k in net.$m.dns1 net.$m.dns2 net.dns1 net.dns2; do
        case $k in net.dns1) [ -n "$found" ] && break ;; esac
        a=$(getprop $k)
        case $a in
            ""|0.0.0.0|127.*|*[!0-9.]*) ;;
            *) case " $found $DNS $gw $lan " in *" $a "*) ;; *) found="$found $a" ;; esac ;;
        esac
    done
    echo $found
}
names_off() { # exactly what was set, because Android keeps a list
    # Only ever once, and not from before a restart (new_boot): Android takes out the first entry that has either end in
    # common, so a second "0 0" would take YAWL's 0-19999
    mv "$RUN/names" "$RUN/names.$$" 2>/dev/null || return
    while read -r i l h; do
        # 4.4.2 wants the range alone, later 4.4 the interface too
        case $(ndc resolver clearifaceforuidrange "$l" "$h" 2>&1) in
            *200*) ;;
            *) ndc resolver clearifaceforuidrange "$i" "$l" "$h" >/dev/null 2>&1 ;;
        esac
    done < "$RUN/names.$$"
    rm -f "$RUN/names.$$"
}
names_set() { # interface, users or ranges of them
    i=$1; shift
    for r in "$@"; do
        out=$(ndc resolver setifaceforuidrange "$i" "${r%-*}" "${r#*-}" 2>&1)
        case $out in
            *200*) echo "$i ${r%-*} ${r#*-}" >> "$RUN/names" ;;
            # Android refuses a user that is in a range already: another package looks after that one
            *) [ "$told" = "$out" ] || say "DNS choice for user $r refused: $out"
                told=$out names=failed ;;
        esac
    done
}
elsewhere() { # the interface of the car's own default route, if that is not the modem
    d=$(car_default)
    d=${d#* }
    for s in $SIM; do case $d in $s*) return ;; esac; done
    echo "$d"
}
names_on() {
    names_off
    names=ok
    if [ "$phone" = 2 ]; then return; fi # svc/yawl.sh: everybody asks by the phone, or by the cable if that goes first
    if [ -z "$applied" ] && [ -n "$(elsewhere)" ]; then
        # Android asks there as well, unless it still has the modem's servers
        a=$(getprop net.dns1)
        case " $asked " in *" ${a:-none} "*) names=free ;; esac
        return
    fi
    if [ "$phone" = 1 ] && [ -z "$applied" ]; then names=free; return; fi
    if [ -z "$applied" ]; then
        ndc resolver setifdns $NODNS "" $DEAD >/dev/null 2>&1
        names_set $NODNS $others
    else
        # Android makes the modem the default for lookups again whenever the modem reconnects. A user's own choice stays.
        names_set "$IF" $others
        if [ -n "$car" ] && [ -n "$nameservers" ]; then names_set "${car#* }" $kia; fi
    fi
}

# The car's own software by the modem while the cable is the default. Its packets start out for the cable, with the
# cable's address, so they are marked, sent the other way and given the modem's address.
kia_on() {
    m=${car#* }
    read -r old < "/proc/sys/net/ipv4/conf/$m/rp_filter"
    echo "$m $old" > "$RUN/rp"
    echo 2 > "/proc/sys/net/ipv4/conf/$m/rp_filter" # answers come in where the kernel does not expect them
    ipt -t mangle -N $KIA
    for u in $kia; do ipt -t mangle -A $KIA -m owner --uid-owner "$u" -j MARK --set-mark $MARK; done
    ipt -t mangle -A OUTPUT -o ethusb+ -j $KIA # only what was going to the cable: never the CarPlay link
    ipt -t nat -I POSTROUTING 1 -o "$m" -m mark --mark $MARK -j MASQUERADE
    ip rule add pref $P_KIA fwmark $MARK iif lo lookup $CAR
    n=0
    for a in $nameservers; do
        ip rule add pref $((P_DNS + n)) to "$a" iif lo lookup $CAR
        n=$((n + 1)); [ $n = 2 ] && break
    done
}
kia_ok() {
    iptables -t mangle -C OUTPUT -o ethusb+ -j $KIA 2>/dev/null &&
        iptables -t nat -C POSTROUTING -o "${car#* }" -m mark --mark $MARK -j MASQUERADE 2>/dev/null
}
kia_off() {
    [ -f "$RUN/rp" ] || return
    read -r m old < "$RUN/rp"
    rm -f "$RUN/rp"
    while iptables -t mangle -D OUTPUT -o ethusb+ -j $KIA 2>/dev/null; do :; done
    iptables -t mangle -F $KIA 2>/dev/null
    iptables -t mangle -X $KIA 2>/dev/null
    while iptables -t nat -D POSTROUTING -o "$m" -m mark --mark $MARK -j MASQUERADE 2>/dev/null; do :; done
    for p in $P_KIA $P_DNS $((P_DNS + 1)); do while ip rule del pref $p 2>/dev/null; do :; done; done
    if [ -d "/proc/sys/net/ipv4/conf/$m" ]; then echo "$old" > "/proc/sys/net/ipv4/conf/$m/rp_filter"; fi
}

guard_status() {
    [ "$1" = "$guard_shown" ] && return
    guard_shown=$1
    say "Modem: $1"
    echo "$1" > "$RUN/modem"
    nemesis setting set --quiet usb.ethernet modem "$1" >/dev/null 2>&1
}
guard() { # every turn of the service; it acts when the connection changed, and looks every 30 s
    a=$(lookups)
    if [ "$a" != "$asked" ]; then # the modem connected again, with other servers
        asked=$a
        if [ -n "$guard_shown" ]; then asks_on; fi
    fi
    if [ -z "$kia" ] && ! users; then
        # Android's package list is not there yet: the car's system users only, until it is
        kia=$SYSTEM others=
        guard_ok || guard_on
        kia=
        return
    fi
    p=$(phone_now)
    # twice more a little later: YAWL gives its entry back a moment after its phone has gone
    if [ "$p" != "$phone" ]; then phone=$p again=3 told= asks=3; fi
    w=
    if [ -z "$applied" ]; then w=$(elsewhere); fi
    if [ "$w" != "$way" ]; then way=$w again=3 told=; fi
    look=$((look + 1))
    if [ $again = 0 ] && [ "$state" = "$applied" ] && [ -n "$look" ] && [ $look -lt 10 ]; then return; fi
    look=0
    if [ "$(cat /data/system/packages.list)" != "$listed" ]; then # an app came or went
        users || { kia=; return; }
        state=stale
    fi
    if ! guard_ok || ! asks_ok; then
        guard_on
        if ! guard_ok || ! asks_ok; then
            guard_off
            say "Refused: $refused"
            guard_status "NOT GUARDED: the firewall refused the rules"
            return
        fi
    fi
    if [ "$state" != "$applied" ] || { [ -f "$RUN/rp" ] && ! kia_ok; }; then
        kia_off
        found=
        nameservers=
        if [ -n "$applied" ] && [ -n "$car" ]; then nameservers=$(servers); kia_on; fi
        names_on
        state=$applied asks=3
    elif [ $again -gt 0 ]; then
        if [ $again = 3 ] || [ $names = failed ]; then names_on; fi
        again=$((again - 1))
    fi
    if [ "$names" = ok ]; then guard_status "Only the car's own software may use it"
    else guard_status "Only the car's own software may use it, but other apps' DNS lookups may pass"; fi
}
