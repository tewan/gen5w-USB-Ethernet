#!/bin/bash
# Builds the drivers for one platform against the head unit's own kernel configuration.
# usage: drivers.sh <linux> <realtek r8152> <tcc803x|tcc897x> <out dir>
set -e
here=$(cd "$(dirname "$0")" && pwd)
linux=$(cd "$1" && pwd) realtek=$(cd "$2" && pwd) soc=$3
mkdir -p "$4"; out=$(cd "$4" && pwd)
CROSS=arm-linux-gnueabi-
mk() { make -s -C "$linux" ARCH=arm CROSS_COMPILE=$CROSS CC=${CROSS}gcc-4.9 HOSTCFLAGS="-O2 -fcommon" LOCALVERSION=-tcc "$@"; }
case $soc in tcc803x) irqs=256 ;; tcc897x) irqs=160 ;; *) echo "unknown platform $soc"; exit 1 ;; esac

# The Telechips platform code is not public, so mainline's oldconfig drops its options. The generated
# headers are therefore written straight from the car's configuration, which decides every structure
# layout. Same method as the HKG USB Wi-Fi drivers, which run on these units.
mk mrproper
cp "$here/config_$soc.txt" "$linux/.config"
yes "" 2>/dev/null | mk oldconfig >/dev/null || true
mk modules_prepare >/dev/null
python3 - "$here/config_$soc.txt" "$linux" <<'PY'
import sys
conf, linux = sys.argv[1:]
mk, h = [], ["/* from the head unit's kernel configuration */\n"]
for line in open(conf):
    if not line.startswith("CONFIG_") or "=" not in line:
        continue
    k, v = line.strip().split("=", 1)
    if k in ("CONFIG_NEED_MACH_IO_H", "CONFIG_WAKELOCK"):
        continue
    mk.append("%s=%s\n" % (k, v))
    h.append("#define %s\n" % {"y": k + " 1", "m": k + "_MODULE 1"}.get(v, k + " " + v))
open(linux + "/.config", "w").writelines(mk)
open(linux + "/include/config/auto.conf", "w").writelines(mk)
open(linux + "/include/generated/autoconf.h", "w").writelines(h)
PY
stamp() {
    echo 3.18.24-tcc > "$linux/include/config/kernel.release"
    echo '#define UTS_RELEASE "3.18.24-tcc"' > "$linux/include/generated/utsrelease.h"
    touch "$linux/include/config/auto.conf.cmd"; sleep 1
    touch "$linux/include/config/auto.conf" "$linux/include/generated/autoconf.h" \
        "$linux/include/config/kernel.release" "$linux/include/generated/utsrelease.h"
}
mkdir -p "$linux/include/mach"
printf '#ifndef __ASM_ARCH_IRQS_H\n#define __ASM_ARCH_IRQS_H\n#define NR_IRQS %s\n#endif\n' $irqs > "$linux/include/mach/irqs.h"
stamp
rm -f "$linux"/include/generated/{bounds,asm-offsets}.h "$linux/arch/arm/kernel/asm-offsets.s" "$linux/kernel/bounds.s"
mk prepare0
stamp

mod=$out/src
rm -rf "$mod"
python3 "$here/patch_drivers.py" "$linux" "$realtek" "$mod"
mk M="$mod" modules
for m in r8152 asix ax88179_178a; do
    ${CROSS}nm "$mod/$m.ko" | grep -q ' U bus_register_notifier' || { echo "$m.ko lacks the Gen5W changes"; exit 1; }
    ${CROSS}strip --strip-debug -o "$out/$m.ko" "$mod/$m.ko"
done
