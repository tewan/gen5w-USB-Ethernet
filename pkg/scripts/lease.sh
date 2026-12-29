#!/system/bin/sh
# Called by the DHCP client. It only writes the lease down; svc/ethernet.sh acts on it.
case $1 in
    deconfig) rm -f "$LEASE" ;;
    bound|renew)
        echo "$ip $mask ${router%% *}" "$dns" > "$LEASE.new"
        mv "$LEASE.new" "$LEASE"
        ;;
esac
exit 0
