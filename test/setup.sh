#!/bin/bash
# Makes what the emulator tests need in work/test: a 3.18.24 kernel for QEMU, a driver for its USB adapter, ARM test tools.
# Run build.sh first. Needs: apt-get install qemu-system-arm cpio curl
set -e
root=$(cd "$(dirname "$0")/.." && pwd) work=${WORK:-$(cd "$(dirname "$0")/.." && pwd)/work}
w=$work/test k=$w/linux
mkdir -p "$w/debs"
CROSS=arm-linux-gnueabi-
mk() { make -s -C "$k" ARCH=arm CROSS_COMPILE=$CROSS CC=${CROSS}gcc-4.9 HOSTCFLAGS=-fcommon LOCALVERSION= "$@"; }
if [ ! -f "$w/zImage" ]; then
    rm -rf "$k"; cp -r "$work/linux" "$k"; rm -rf "$k/include/mach"
    mk mrproper
    # the car's configuration, on an emulated board
    grep -vE 'CONFIG_(ARCH_TCC|TCC_|MACH_TCC|CROSS_COMPILE|ARCH_MULTIPLATFORM|CMDLINE|DEBUG_INFO|DEBUG_LL|EARLY_PRINTK|PCI|VIRTIO|NETFILTER_XT_MATCH_OWNER|USB_OHCI|DEBUG_ICEDCC|DEBUG_UART|USB_NET_CDC_NCM|USB_DUMMY_HCD|USB_CONFIGFS)' \
        "$root/build/config_tcc803x.txt" > "$k/.config"
    for o in ARCH_MULTIPLATFORM ARCH_MULTI_V7 ARCH_VIRT PCI PCI_HOST_GENERIC USB_OHCI_HCD USB_OHCI_HCD_PCI SERIAL_AMBA_PL011 \
        SERIAL_AMBA_PL011_CONSOLE VIRTIO VIRTIO_PCI VIRTIO_NET NETFILTER_XT_MATCH_OWNER DEVTMPFS DUMMY BLK_DEV_INITRD RD_GZIP \
        USB_NET_CDC_NCM USB_DUMMY_HCD USB_CONFIGFS USB_CONFIGFS_NCM USB_CONFIGFS_F_LB_SS; do echo "CONFIG_$o=y"; done >> "$k/.config"
    echo '# CONFIG_DEBUG_LL is not set' >> "$k/.config"
    yes "" 2>/dev/null | mk oldconfig >/dev/null 2>&1 || true
    # old section flags that a current assembler refuses
    grep -rlE '#alloc' "$k/arch/arm" | xargs sed -i -E 's/, *#alloc, *#execinstr/, "ax"/; s/, *#alloc/, "a"/'
    # The emulated controller fails at once where a real one needs time on the wire. usbnet tries its status endpoint again
    # at once, so unplugging could make the two go round for ever
    sed -i 's/^\t\tif (!ep) {$/\t\tif (!ep \&\& type == PIPE_INTERRUPT)\n\t\t\tcontinue;\n&/' "$k/drivers/usb/gadget/udc/dummy_hcd.c"
    grep -q 'type == PIPE_INTERRUPT)$' "$k/drivers/usb/gadget/udc/dummy_hcd.c"
    mk -j"$(nproc)" zImage > "$w/kernel.log" 2>&1 || { tail -20 "$w/kernel.log"; exit 1; }
    cp "$k/arch/arm/boot/zImage" "$w/zImage"
fi
m=$w/cdc; rm -rf "$m"; mkdir "$m"
cp "$k/drivers/net/usb/cdc_ether.c" "$root/build/gen5w.h" "$m/"
python3 - "$m/cdc_ether.c" <<'P'
import sys
s = open(sys.argv[1]).read()
for old, new in (("FLAG_ETHER | ", ""), ("static const struct driver_info\tcdc_info", "GEN5W_BIND(usbnet_cdc_bind)\nstatic const struct driver_info\tcdc_info"),
                 (".bind =\t\tusbnet_cdc_bind", ".bind =\t\tusbnet_cdc_bind_named"),
                 ("#include <linux/usb/usbnet.h>", '#include <linux/usb/usbnet.h>\n#include "gen5w.h"'),
                 ("usbnet_probe,", "gen5w_probe,"), ("module_usb_driver(", "GEN5W_USB_DRIVER("),
                 # by its ID, as the shipped drivers know their adapters, and not only by its class
                 ("products[] = {", "products[] = {\n{ USB_DEVICE_AND_INTERFACE_INFO(0x0525, 0xa4a2, USB_CLASS_COMM, USB_CDC_SUBCLASS_ETHERNET, USB_CDC_PROTO_NONE),\n\t.driver_info = (unsigned long)&cdc_info },\n{ } };\nstatic const struct usb_device_id not_used[] __maybe_unused = {"), ("usbnet_disconnect,", "gen5w_disconnect,")):
    assert old in s, old
    s = s.replace(old, new, 1)
open(sys.argv[1], "w").write(s)
P
echo 'obj-m := cdc_ether.o' > "$m/Makefile"
mk M="$m" modules 2>&1 | grep -v 'Symbol version' || true
# The shipped drivers' source for this kernel: its struct device is not laid out like the car's (no PINCTRL, no PM domains)
d=$w/drivers; rm -rf "$d"; cp -r "$work/out/tcc803x/src" "$d"; find "$d" -name '*.o' -delete -o -name '*.ko' -delete -o -name '*.mod.c' -delete
mk M="$d" modules 2>&1 | grep -v 'Symbol version' || true
cat > "$m/as.c" <<'C'
#include <stdlib.h>
#include <unistd.h>
int main(int c, char **v) { return c < 3 || setgid(atoi(v[1])) || setuid(atoi(v[1])) || execv(v[2], v + 2); }
C
${CROSS}gcc -static -o "$w/as" "$m/as.c"
cat > "$m/uev.c" <<'C'
#include <linux/netlink.h>
#include <stdio.h>
#include <sys/socket.h>
#include <unistd.h>
int main(void) /* prints what the kernel announces, as Android's daemons hear it */
{
    struct sockaddr_nl a = { .nl_family = AF_NETLINK, .nl_groups = 1 };
    char b[8192];
    int s = socket(AF_NETLINK, SOCK_RAW, NETLINK_KOBJECT_UEVENT), n;
    if (s < 0 || bind(s, (void *)&a, sizeof a)) return 1;
    while ((n = recv(s, b, sizeof b - 1, 0)) > 0) { b[n] = 0; puts(b); fflush(stdout); }
    return 1;
}
C
${CROSS}gcc -static -o "$w/uev" "$m/uev.c"
cat > "$m/dnsd.c" <<'C'
#include <arpa/inet.h>
#include <string.h>
int main(int c, char **v) /* answers every question on the given address with 203.0.113.9 */
{
    struct sockaddr_in a = { .sin_family = AF_INET, .sin_port = htons(53) }, f;
    static const unsigned char r[] = { 0xc0, 12, 0, 1, 0, 1, 0, 0, 0, 60, 0, 4, 203, 0, 113, 9 };
    unsigned char b[1500];
    int s = socket(AF_INET, SOCK_DGRAM, 0), n;
    if (c != 2 || !inet_aton(v[1], &a.sin_addr) || bind(s, (void *)&a, sizeof a)) return 1;
    for (;;) {
        socklen_t l = sizeof f;
        n = recvfrom(s, b, sizeof b - sizeof r, 0, (void *)&f, &l);
        if (n < 12) continue;
        b[2] |= 0x80; b[3] = 0x80; b[7] = 1;
        memcpy(b + n, r, sizeof r);
        sendto(s, b, n + sizeof r, 0, (void *)&f, l);
    }
}
C
${CROSS}gcc -static -o "$w/dnsd" "$m/dnsd.c"
# a phone: gadgetfs beside the kernel's own configfs, and the program that plays it
g=$w/gadgetfs; rm -rf "$g"; mkdir "$g"
sed -E 's/^(\t\tfd->f_op = &ep0?_io_operations;)/\1 fd->f_mode |= FMODE_CAN_READ | FMODE_CAN_WRITE;/' "$k/drivers/usb/gadget/legacy/inode.c" > "$g/gadgetfs.c" # broken in this release
echo 'obj-m := gadgetfs.o' > "$g/Makefile"
mk M="$g" modules 2>&1 | grep -v 'Symbol version' || true
${CROSS}gcc -static -pthread -o "$w/phone" "$root/test/phone.c"
# YAWL USB Tether and YAWL AA Tunnel themselves (AGPL-3.0), to run beside it. Only for the tests: nothing of them is in this package.
# Needs: apt-get install gcc-arm-linux-gnueabihf autoconf automake libtool pkg-config
y=$w/yawl
if [ ! -f "$y/aa-tunnel" ]; then
    rm -rf "$y"; mkdir "$y"
    get() { git init -q "$y/$1"; git -C "$y/$1" fetch -q --depth 1 "$2" "$3"; git -C "$y/$1" -c advice.detachedHead=false checkout -q FETCH_HEAD; }
    get src https://github.com/alexkozler/Gen5W-YAWL-USB-Tether 15410d3b6032e71a817b5c2cc8d4302519e60a94   # 0.2.4
    get libusb https://github.com/libusb/libusb 15a7ebb4d426c5ce196684347d2b7cafad862626
    (cd "$y/libusb"; autoreconf -fi; ./configure --host=arm-linux-gnueabihf --prefix="$y/usb" --disable-udev --disable-shared --enable-static
        make -j"$(nproc)" install) > "$y/log" 2>&1 || { tail "$y/log"; exit 1; }
    arm-linux-gnueabihf-gcc -Os -std=c11 -static "$y"/src/native/*.c -I"$y/usb/include/libusb-1.0" "$y/usb/lib/libusb-1.0.a" -pthread -o "$y/usb-tether"
    get aa https://github.com/alexkozler/Gen5W-YAWL-AA-Tunnel d57b83b1731eb6e2c916b0238a8522e41f3f7779   # 0.3.4
    arm-linux-gnueabihf-gcc -O2 -static "$y/aa/native/internet.c" -o "$y/aa-tunnel"
fi
base=http://ports.ubuntu.com/ubuntu-ports
for c in main universe; do curl -sfL "$base/dists/noble/$c/binary-armhf/Packages.gz" | gzip -d; done > "$w/Packages"
for p in iptables libxtables12 libip4tc2 libip6tc2 libc6 busybox-static mksh libmnl0 libnftnl11 libnetfilter-conntrack3 libnfnetlink0 libgcc-s1 \
    iproute2 libbpf1 libbsd0 libmd0 libcap2 libcap2-bin libelf1t64 libselinux1 libpcre2-8-0 zlib1g libzstd1 libtirpc3t64 libdb5.3t64; do
    f=$(grep -A40 -x "Package: $p" "$w/Packages" | grep -m1 '^Filename: '); f=${f#Filename: }
    [ -f "$w/debs/${f##*/}" ] || curl -sfL -o "$w/debs/${f##*/}" "$base/$f"
done
echo ready
