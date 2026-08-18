#!/bin/sh
# Minimal init for a serial-only rescue rootfs.
/bin/busybox --install -s /bin 2>/dev/null || true
mount -t proc none /proc
mount -t sysfs none /sys
mount -t devtmpfs none /dev 2>/dev/null || mdev -s
mount -t tmpfs none /tmp
echo "dongle-re rescue rootfs — $(uname -a)"
exec /bin/sh
