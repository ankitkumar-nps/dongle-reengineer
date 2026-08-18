#!/usr/bin/env bash
# Patch a kernel .config for serial-only headless boot on small SoCs.
set -euo pipefail
CFG="${1:?path to .config}"

set_y() { sed -i "s|^# $1 is not set|$1=y|; t; s|^$1=.*|$1=y|" "$CFG"; grep -q "^$1=y" "$CFG" || echo "$1=y" >> "$CFG"; }
set_n() { sed -i "s|^$1=.*|# $1 is not set|" "$CFG"; }

# Console + earlyprintk
set_y CONFIG_SERIAL_8250
set_y CONFIG_SERIAL_8250_CONSOLE
set_y CONFIG_SERIAL_AMBA_PL011
set_y CONFIG_SERIAL_AMBA_PL011_CONSOLE
set_y CONFIG_SERIAL_MSM
set_y CONFIG_SERIAL_MSM_CONSOLE
set_y CONFIG_EARLY_PRINTK
set_y CONFIG_DEVTMPFS
set_y CONFIG_DEVTMPFS_MOUNT

# Trim RAM: kill framebuffer, DRM, sound, wireless drivers by default.
set_n CONFIG_DRM
set_n CONFIG_FB
set_n CONFIG_SOUND
set_n CONFIG_WIRELESS

# Ship initramfs embedded so we can boot without an rfs partition mounted yet.
set_y CONFIG_BLK_DEV_INITRD
sed -i "s|^CONFIG_INITRAMFS_SOURCE=.*|CONFIG_INITRAMFS_SOURCE=\"\"|" "$CFG"

echo "patched $CFG for serial-only headless boot"
