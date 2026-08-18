# Minimal cross-build Makefile for a serial-only console rootfs + kernel.
# Fill ARCH/CROSS/DEFCONFIG once the SoC is confirmed.
#
#   ARCH=arm64  CROSS_COMPILE=aarch64-linux-gnu-  → Qualcomm/Amlogic modern
#   ARCH=arm    CROSS_COMPILE=arm-linux-gnueabihf- → older MSM/MT SoCs
#
# Usage:
#   make prep         # fetch kernel + busybox sources
#   make kernel       # cross-compile mainline kernel
#   make rootfs       # build BusyBox rootfs + init
#   make image        # concatenate into a bootable initramfs
#   make clean

ARCH            ?= arm64
CROSS_COMPILE   ?= aarch64-linux-gnu-
DEFCONFIG       ?= defconfig
KERNEL_VER      ?= 6.10.14
BUSYBOX_VER     ?= 1.36.1
JOBS            ?= $(shell nproc)

ROOT   := $(CURDIR)
KDIR   := $(ROOT)/kernel
RFSDIR := $(ROOT)/rootfs
OUT    := $(ROOT)/out

KERNEL_URL  := https://cdn.kernel.org/pub/linux/kernel/v6.x/linux-$(KERNEL_VER).tar.xz
BUSYBOX_URL := https://busybox.net/downloads/busybox-$(BUSYBOX_VER).tar.bz2

.PHONY: all prep kernel rootfs image clean distclean

all: image

prep:
	@mkdir -p $(KDIR) $(RFSDIR) $(OUT)
	@test -d $(KDIR)/linux-$(KERNEL_VER) || ( \
	  cd $(KDIR) && curl -LO $(KERNEL_URL) && tar xf linux-$(KERNEL_VER).tar.xz )
	@test -d $(RFSDIR)/busybox-$(BUSYBOX_VER) || ( \
	  cd $(RFSDIR) && curl -LO $(BUSYBOX_URL) && tar xf busybox-$(BUSYBOX_VER).tar.bz2 )

kernel: prep
	$(MAKE) -C $(KDIR)/linux-$(KERNEL_VER) ARCH=$(ARCH) CROSS_COMPILE=$(CROSS_COMPILE) $(DEFCONFIG)
	# Enable serial console + disable framebuffer to save RAM
	./enable_console.sh $(KDIR)/linux-$(KERNEL_VER)/.config
	$(MAKE) -C $(KDIR)/linux-$(KERNEL_VER) ARCH=$(ARCH) CROSS_COMPILE=$(CROSS_COMPILE) -j$(JOBS) Image dtbs modules
	@mkdir -p $(OUT)
	cp $(KDIR)/linux-$(KERNEL_VER)/arch/$(ARCH)/boot/Image $(OUT)/Image

rootfs: prep
	$(MAKE) -C $(RFSDIR)/busybox-$(BUSYBOX_VER) ARCH=$(ARCH) CROSS_COMPILE=$(CROSS_COMPILE) defconfig
	sed -i 's|^# CONFIG_STATIC.*|CONFIG_STATIC=y|' $(RFSDIR)/busybox-$(BUSYBOX_VER)/.config
	$(MAKE) -C $(RFSDIR)/busybox-$(BUSYBOX_VER) ARCH=$(ARCH) CROSS_COMPILE=$(CROSS_COMPILE) -j$(JOBS)
	$(MAKE) -C $(RFSDIR)/busybox-$(BUSYBOX_VER) ARCH=$(ARCH) CROSS_COMPILE=$(CROSS_COMPILE) \
	    CONFIG_PREFIX=$(OUT)/rootfs install
	# Minimum viable init + serial getty
	install -d $(OUT)/rootfs/{proc,sys,dev,etc,tmp,run,root}
	install -m 0755 rootfs-init.sh $(OUT)/rootfs/init

image: kernel rootfs
	cd $(OUT)/rootfs && find . | cpio -o -H newc | gzip -9 > $(OUT)/initramfs.cpio.gz
	@echo "artifacts:"
	@ls -lh $(OUT)/Image $(OUT)/initramfs.cpio.gz

clean:
	$(MAKE) -C $(KDIR)/linux-$(KERNEL_VER) ARCH=$(ARCH) CROSS_COMPILE=$(CROSS_COMPILE) clean || true
	$(MAKE) -C $(RFSDIR)/busybox-$(BUSYBOX_VER) clean || true
	rm -rf $(OUT)

distclean:
	rm -rf $(KDIR) $(RFSDIR) $(OUT)
