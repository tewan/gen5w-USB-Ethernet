#!/usr/bin/env python3
"""Collect the drivers into one out-of-tree module directory, with the Gen5W changes of gen5w.h.
usage: patch_drivers.py <linux> <realtek r8152> <out dir>"""
import re
import shutil
import sys
from pathlib import Path

linux, realtek, out = map(Path, sys.argv[1:4])
here = Path(__file__).resolve().parent
usb = linux / "drivers/net/usb"


def sub(text, old, new, count=1):
    """Every replacement has to match, or a newer source would silently go out unpatched."""
    if text.count(old) != count:
        sys.exit("expected %d of %r, found %d" % (count, old, text.count(old)))
    return text.replace(old, new)


out.mkdir(parents=True, exist_ok=True)
for f in ("asix.h", "asix_common.c"):
    shutil.copy(str(usb / f), str(out / f))
for f in (realtek / "compatibility.h", here / "gen5w.h"):
    shutil.copy(str(f), str(out / f.name))

s = (realtek / "r8152.c").read_text()
s = sub(s, '#include "compatibility.h"', '#include "compatibility.h"\n#include "gen5w.h"')
s = sub(s, "\tSET_NETDEV_DEV(netdev, &intf->dev);\n\ttp = netdev_priv(netdev);",
        "\tSET_NETDEV_DEV(netdev, &intf->dev);\n\tstrcpy(netdev->name, GEN5W_NAME);\n\tgen5w_hide(intf, true);\n\ttp = netdev_priv(netdev);")
s = sub(s, "out:\n\tfree_netdev(netdev);\n\treturn ret;", "out:\n\tgen5w_hide(intf, false);\n\tfree_netdev(netdev);\n\treturn ret;")
s = sub(s, "\t\t\ttp->rtl_ops.unload(tp);\n\t\tfree_netdev(netdev);\n",
        "\t\t\ttp->rtl_ops.unload(tp);\n\t\tfree_netdev(netdev);\n\t\tgen5w_hide(intf, false);\n")
s = sub(s, "module_usb_driver(rtl8152_driver);", "GEN5W_USB_DRIVER(rtl8152_driver);") # the one for kernels before 5.7
# Realtek's factory tool interface: raw register and eFuse writes, with no use in a car.
a = s.index("static int rtltool_ioctl(")
b = s.index("static int rtl8152_ioctl(")
s = s[:a] + "static int rtltool_ioctl(struct r8152 *tp, struct ifreq *ifr)\n{\n\treturn -EOPNOTSUPP;\n}\n\n" + s[b:]
# A quirk of one PCI host controller, which would need PCI in the kernel (the tcc897x has none).
a = s.index("static int rtl_hc_support_sg(")
b = s.index("\n}\n", a) + 3
s = s[:a] + "static int rtl_hc_support_sg(struct usb_device *udev)\n{\n\treturn 0;\n}\n" + s[b:]
(out / "r8152.c").write_text(s)

for name in ("asix_devices.c", "ax88172a.c", "ax88179_178a.c"):
    s = (usb / name).read_text()
    binds = sorted(set(re.findall(r"\.bind\s*=\s*(\w+),", s)))
    s = re.sub(r"(\.bind\s*=\s*)(\w+),", r"\1\2_named,", s)
    s = re.sub(r"FLAG_ETHER \|\s*", "", s)
    if "FLAG_ETHER" in s or not binds:
        sys.exit("unexpected driver_info in " + name)
    first = re.search(r"^(static )?const struct driver_info", s, re.M).start()
    s = s[:first] + "".join("GEN5W_BIND(%s)\n" % b for b in binds) + "\n" + s[first:]
    last = list(re.finditer(r"^#include .*$", s, re.M))[-1].end()
    s = s[:last] + '\n#include "gen5w.h"' + s[last:]
    if "usbnet_probe" in s:
        s = sub(s, "usbnet_probe,", "gen5w_probe,")
        s = sub(s, "usbnet_disconnect,", "gen5w_disconnect,")
    if "module_usb_driver" in s:
        s = sub(s, "module_usb_driver(", "GEN5W_USB_DRIVER(")
    (out / name).write_text(s)

# CDC devices are left alone on purpose: a generic driver could take over the car's own modem.
(out / "Makefile").write_text(
    "obj-m := r8152.o asix.o ax88179_178a.o\n"
    "asix-y := asix_devices.o asix_common.o ax88172a.o\n"
    "CFLAGS_r8152.o := -DLINUX_VERSION_MAJOR=$(VERSION) -DLINUX_VERSION_PATCHLEVEL=$(PATCHLEVEL)"
    " -DLINUX_VERSION_SUBLEVEL=$(SUBLEVEL)\n")
