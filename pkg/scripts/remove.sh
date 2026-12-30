#!/system/bin/sh
# NEMESIS has stopped the service by now. Routes, DNS and firewall go back first, then the drivers.
D=${0%/*}/..
sh "$D/svc/ethernet.sh" down
rm -f /data/gen5w.eth/app.jar /data/gen5w.eth/app.sh /data/gen5w.eth/version /data/dalvik-cache/data@gen5w.eth@app.jar@classes.dex
rmdir /data/gen5w.eth 2>/dev/null
for m in r8152 asix ax88179_178a; do
    if [ -d /sys/module/$m ]; then rmmod $m; fi
done
exit 0
