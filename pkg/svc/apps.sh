# Part of svc/ethernet.sh: App compatibility, off by default.
#
# Android 4.4 calls the modem the active connection although the cable is in use, and apps that must not use the
# modem then block themselves. With this on, an added app is started with one class of ours in front (app/src): when
# the app asks what the connection is, it hears "Ethernet" while the cable is the default route. It is a system
# property for each app, wrap.<app>, that makes Android do that. No file of an app or of Android is changed, the
# car's own software is never on the list, and a restart of the unit clears the properties.
W=/data/gen5w.eth   # a short path that every app can read

apps_say() {
    [ "$1" = "$apps_shown" ] && return
    apps_shown=$1
    say "Apps: $1"
    echo "$1" > "$RUN/apps"
    nemesis setting set --quiet usb.ethernet appstate "$1" >/dev/null 2>&1
}
apps_off() {
    if [ -f "$RUN/wrapped" ]; then
        while read -r n; do setprop "wrap.$n" ""; done < "$RUN/wrapped"
    fi
    rm -f "$RUN/wrapped" "$RUN/apps" "$RUN/apps.check"
    # not the files: an app that is starting right now may need them. They go when the package does
}
apps_files() {
    mkdir -p $W && chmod 755 $W || return 1
    v=$(grep '^package-version=' "$D/NEMESIS.data") had=
    [ -f $W/version ] && read -r had < $W/version
    if [ "$had" != "$v" ]; then
        rm -f $W/version
        cat "$D/bin/app.jar" > $W/app.jar && cat "$D/bin/app.sh" > $W/app.sh || return 1
        chmod 644 $W/app.jar; chmod 755 $W/app.sh
        echo "$v" > $W/version
    fi
}
apps_check() { # as root first, which lets Android prepare the class for all, then exactly as the app $1 would
    export CLASSPATH=$W/app.jar
    "$BB" timeout 30 /system/bin/app_process /system/bin gen5w.ethernet.Front check > "$RUN/apps.check" 2>&1
    "$BB" timeout 30 "$BB" setuidgid "$1:$1" /system/bin/app_process /system/bin gen5w.ethernet.Front check >> "$RUN/apps.check" 2>&1
    r=$?
    unset CLASSPATH
    return $r
}
apps() { # when the list of apps is new. Those that run already are the ones that start with the car: left alone
    [ "$helped" = 1 ] && [ -n "$kia" ] && [ "$apps_for" != "$listed" ] || return
    turns=$((turns + 1)) # the connection first: the check takes some seconds
    [ -n "$applied" ] || [ $turns -gt 10 ] || return
    apps_for=$listed
    if ! apps_files; then apps_say "Off: cannot write to $W"; return; fi
    running=" "
    for p in /proc/[0-9]*/status; do
        while read -r k u _; do
            if [ "$k" = Uid: ]; then running="$running$u "; break; fi
        done 2>/dev/null < "$p"
    done
    if [ -f "$RUN/wrapped" ]; then # from before a restart of the unit, which cleared the properties
        while read -r n; do if [ -n "$(getprop "wrap.$n")" ]; then echo "$n"; fi; done < "$RUN/wrapped" > "$RUN/wrapped.new"
        mv "$RUN/wrapped.new" "$RUN/wrapped"
    fi
    todo= first=
    while read -r name uid _ _ _ groups _; do
        case $packages in *" $name "*) continue ;; esac  # came with the car
        case $name in com.nemesis.*|org.jellyfin.*|*[!A-Za-z0-9._]*) continue ;; esac
        [ "$uid" -ge 10000 ] || continue
        case ",$groups," in *,3003,*|,,) ;; *) continue ;; esac  # may use the internet at all
        case $running in *" $uid "*) continue ;; esac
        n=${name:0:26} # Android cuts the property's name off there: not if that means another app too
        same=0
        while read -r other _; do [ "${other:0:26}" = "$n" ] && same=$((same + 1)); done < /data/system/packages.list
        [ $same = 1 ] || continue
        [ -z "$(getprop "wrap.$n")" ] || continue
        todo="$todo $n" first=${first:-$uid}
    done < /data/system/packages.list
    if [ -n "$todo" ]; then
        if ! apps_check "$first"; then
            apps_off_keep=$(cat "$RUN/apps.check")
            apps_off
            echo "$apps_off_keep" > "$RUN/apps.check"
            apps_say "Off: does not work on this head unit, see the report"
            return
        fi
        for n in $todo; do
            echo "$n" >> "$RUN/wrapped" # first the note, so that it can always be undone
            setprop "wrap.$n" "/system/bin/sh $W/app.sh"
        done
    fi
    list=
    [ -f "$RUN/wrapped" ] && list=$(cat "$RUN/wrapped")
    if [ -n "${list% }" ]; then apps_say "On for: $(echo $list)"; else apps_say "On, but no added app needs it"; fi
}
