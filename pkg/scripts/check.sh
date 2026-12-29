#!/system/bin/sh
# Refuses to install where the drivers cannot work: they fit one kernel version on two platforms.
soc=$(getprop ro.board.platform)
read -r kernel < /proc/sys/kernel/osrelease
case $soc in
    tcc803x|tcc897x) ;;
    *) echo "Not for this head unit: platform is $soc"; exit 1 ;;
esac
if [ "$kernel" != 3.18.24-tcc ]; then
    echo "Not for this head unit: kernel is $kernel"
    exit 1
fi
