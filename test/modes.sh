# An adapter with two ways to work, as an AX88179A has: its own (a vendor-specific interface) and a generic one that the
# car's kernel has a driver for, cdc_ncm. The kernel plays the adapter itself (dummy_hcd), so it has the right ID and
# configurations but no Ethernet chip: this tests which configuration is chosen, not the data.
export PATH=/system/bin:/system/xbin
b=/bin/busybox G=/config/usb_gadget/a M=/drivers
ok() { d=$1; shift; if "$@" >/tmp/out 2>&1; then echo "PASS $d"; else echo "FAIL $d"; cat /tmp/out; $b dmesg | $b tail -25; fi; }
$b mkdir -p /config; $b mount -t configfs none /config
cd /config/usb_gadget && $b mkdir a && cd a || { echo "FAIL no gadget"; exit; }
echo "$1" > idVendor; echo "$2" > idProduct; echo 0x0200 > bcdDevice; echo 0x0200 > bcdUSB; echo 0 > bDeviceClass
$b mkdir functions/SourceSink.0 functions/ncm.0 configs/c.1 configs/c.2
$b ln -s "$G/functions/SourceSink.0" configs/c.1/; $b ln -s "$G/functions/ncm.0" configs/c.2/
udc=$($b ls /sys/class/udc | $b head -1)
plug() { echo "$udc" > $G/UDC; sleep 3; }
unplug() { echo "" > $G/UDC; sleep 2; }
dev() { for v in /sys/bus/usb/devices/*/idVendor; do [ "0x$(cat $v)" = "$ID" ] && echo "${v%/idVendor}"; done; }
ID=$1
mode() { x=$(cat "$(dev)/bConfigurationValue"); echo "configuration $x"; $b ls /sys/class/net; [ "$x" = "$1" ]; }
ncm() { $b ls -d /sys/bus/usb/drivers/cdc_ncm/*:* 2>/dev/null; }
/bin/uev > /tmp/uev &
plug
ok "$3: without the driver the car's own cdc_ncm takes it, as seen in the car" mode 2
ok "$3: and it does have it" [ -n "$(ncm)" ]
insmod $M/$3.ko; sleep 2
ok "$3: loaded later, it switches the adapter to its own way" mode 1
ok "$3: cdc_ncm let go" [ -z "$(ncm)" ]
ok "$3: and no second interface was made of the generic way" [ ! -d /sys/class/net/ethusb1 ]
unplug; : > /tmp/uev; plug
ok "$3: plugged in later, its own way at once" mode 1
ok "$3: the car's driver never got it" [ -z "$($b grep '^add@.*/net/usb' /tmp/uev)$(ncm)" ]
echo 2 > "$(dev)/bConfigurationValue"; sleep 2
ok "$3: switched to the generic way by something else, it goes back" mode 1
ok "$3: still no second interface" [ -z "$($b grep "^add@.*/net/ethusb1" /tmp/uev)" ]
unplug; $b rmmod $3; plug
ok "$3: unloaded, the car has it again" mode 2
unplug
$b dmesg | $b grep -E 'BUG|Oops|WARNING|Unable to handle' && echo "FAIL kernel complaints"
$b killall uev; rm -f $G/configs/c.1/SourceSink.0 $G/configs/c.2/ncm.0; cd /; $b rmdir $G/configs/* $G/functions/* $G; $b umount /config
