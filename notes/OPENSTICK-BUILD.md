# Building the tailored OpenStick Debian image (our notes)

Builder: **kinsamanka/OpenStick-Builder** (debian branch). Produces a mainline-Linux
(Debian trixie, postmarketOS MSM8916 kernel) image for the MSM8916 dongle.
Our board = **UFI003** → device tree **`thwc-ufi001c`** (set post-install in
`/boot/extlinux/extlinux.conf`, or leave default `yiming-uz801v3` and change if it
boot-loops).

## Host
Built on local **WSL `Ubuntu` = 26.04** (4 cores, ~940G free, passwordless sudo).
Builder officially targets 22.04, so three 26.04/clock fixes were needed — see
`openstick-builder-ubuntu2604.patch` and the steps below.

## Reproduce
```sh
git clone --recurse-submodules https://github.com/kinsamanka/OpenStick-Builder.git
cd OpenStick-Builder

# --- 26.04 / clock fixes (see openstick-builder-ubuntu2604.patch) ---
# 1) apt date-check off on host (this box's clock ran ~5h behind real UTC)
printf 'Acquire::Check-Date "false";\nAcquire::Check-Valid-Until "false";\n' \
  | sudo tee /etc/apt/apt.conf.d/99no-check-date
# 2) correct the clock (Debian sqv rejects "not-live-yet" signatures otherwise)
sudo date -s "$(curl -sI https://www.google.com | grep -i '^date:' | cut -d' ' -f2-)"
# 3) qemu static binary name + symlink
sed -i 's/qemu-user-static/qemu-user-binfmt/' scripts/install_deps.sh
sudo ln -sf /usr/bin/qemu-aarch64 /usr/bin/qemu-aarch64-static
# 4) trixie package rename
sed -i 's/libconfig9/libconfig11/' scripts/setup.sh

sudo ./build.sh          # or run the step scripts individually
```

## Outputs (`files/`)
`aboot.mbn hyp.mbn rpm.mbn sbl1.mbn tz.mbn` · `gpt_both0.bin` · `boot.bin` · `rootfs.bin`
(`rpm/sbl1/tz` come from the DragonBoard 410c signed bootloader that `extract_fw.sh`
downloads; `aboot`=lk2nd, `hyp`=qhypstub, both compiled locally.)

## Flash (EDL + fastboot) — do NOT wipe radio/IMEI
Our stock radio partitions are already backed up in `backups/full-20260818/`
(modem, modemst1, modemst2, fsc, fsg, persist, sec) + SHA256SUMS.
```sh
edl w aboot files/aboot.mbn        # via bkerler edl (Windows: tools/win)
edl e boot ; edl reset             # drop into lk2nd fastboot
fastboot flash partition files/gpt_both0.bin
fastboot flash aboot files/aboot.mbn
fastboot flash hyp   files/hyp.mbn
fastboot flash rpm   files/rpm.mbn
fastboot flash sbl1  files/sbl1.mbn
fastboot flash tz    files/tz.mbn
fastboot flash boot  files/boot.bin
fastboot flash rootfs files/rootfs.bin
# restore radio/IMEI from OUR backup:
for n in fsc fsg modem modemst1 modemst2 persist sec; do
    fastboot flash $n ../dongle-reengineer/backups/full-20260818/$n.bin
done
fastboot reboot
```

## First boot
- WiFi AP `Openstick` / pass `openstick`, dongle at `192.168.4.1`
- USB gadget `usb0` → dongle at `192.168.5.1` (headless shell path, no WiFi needed)
- login `user` / `1`
- if not UZ801: `sed -i 's/yiming-uz801v3/thwc-ufi001c/' /boot/extlinux/extlinux.conf`

## Then (our "soul device" goal)
Install python3 + our meter script; POST JSON to ThingsBoard over the dongle's own
WiFi/LTE uplink. Mirror the Pi model: `socat 1883 -> iot.iotnp.com:1883` (mqtt-bridge)
+ reachability check, tailscale for admin. No Pi. See SESSION-CONTEXT.md.
