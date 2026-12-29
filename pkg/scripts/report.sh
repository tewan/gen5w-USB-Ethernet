#!/system/bin/sh
# The Report button: the long form of bin/status.sh into the service's log (NEMESIS Manager, Logs).
D=${0%/*}/..
{ echo "===== report"; sh "$D/bin/status.sh" -v; echo "====="; } >> /data/nemesis/logs/usb.ethernet/usb-ethernet.log 2>&1
echo "Written. See Logs, usb-ethernet"
