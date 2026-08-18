# build/ — kernel + rootfs cross-compile

## Prereqs (Debian/Ubuntu host)
```
sudo apt install build-essential bc bison flex libssl-dev libncurses-dev \
                 crossbuild-essential-arm64 crossbuild-essential-armhf \
                 cpio gzip xz-utils curl
```

## Typical run
```
# arm64 (aarch64) target, e.g. modern Qualcomm/Amlogic
make ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- prep kernel rootfs image

# armv7 target, e.g. older MSM8916, MT7628
make ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf- prep kernel rootfs image
```

Artifacts land in `build/out/`:
- `Image` — kernel
- `initramfs.cpio.gz` — headless BusyBox rescue rootfs

## Booting via U-Boot (once we have a prompt)
```
=> tftp ${kernel_addr_r} Image
=> tftp ${ramdisk_addr_r} initramfs.cpio.gz
=> setenv bootargs 'console=ttyMSM0,115200 earlyprintk'
=> booti ${kernel_addr_r} ${ramdisk_addr_r} ${fdt_addr_r}
```
(Substitute the correct console name: `ttyMSM0`, `ttyAMA0`, `ttyS0`, `ttyHS0`,
 depending on SoC — the vendor bootlog will show it.)

## Once serial rescue works
Swap the BusyBox rootfs for an Alpine `minirootfs` for a real package manager:
```
curl -LO https://dl-cdn.alpinelinux.org/alpine/latest-stable/releases/aarch64/alpine-minirootfs-3.20.3-aarch64.tar.gz
mkdir -p out/alpine && tar -xzf alpine-minirootfs-*.tar.gz -C out/alpine
```
