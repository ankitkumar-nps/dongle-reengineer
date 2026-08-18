# dongle-re — Streaming Dongle / SBC Reverse-Engineering Project

## Goal
Break stock bootloader security on the attached dongle, bypass the vendor OS, and
run a lightweight mainline-Linux userland (postmarketOS / Alpine / Armbian /
Buildroot) with a **serial-only headless console**.

## Legal scope
This repository targets **hardware physically owned by the operator**. Every action
here (UART probing, eMMC dump, boot-ROM entry, kernel replacement) is homebrew-class
work of the kind that projects like postmarketOS, LineageOS, and OpenWrt do daily.
Do not run any of it against devices you do not own.

## Current device probe (recorded 2026-08-18)
- USB descriptor observed: `05c6:9091` — **Qualcomm, Inc. HS-USB Diagnostic**.
- Kernel module `qmi_wwan` bound to it (RmNet + QMI-style enumeration).
- No `/dev/ttyUSB*` yet — Linux is exposing it as a WWAN/modem device, not a
  serial console. `qcserial` will need to grab the right interface, or we bind
  it manually via `driverctl` / new_id.
- **Working hypothesis:** this is a Qualcomm-based USB LTE/MiFi modem, not a
  Fire-TV-style streamer. Confirm by SoC markings before continuing.

If confirmed Qualcomm → primary exploit path is **Sahara + Firehose (EDL 9008)**
using `bkerler/edl` and vendor programmer files.
If actually MediaTek → fall back to **kamakiri / amonet / mtkclient** BROM path.
If Amlogic → **USB Burning Tool** protocol via `pyamlboot`.

## Repo layout
```
dongle-re/
├── CLAUDE.md          ← this file, project charter + device state
├── RESEARCH.md        ← UART probing method, SoC exploit notes
├── scripts/
│   ├── identify_device.sh   probe USB + suggest next tools
│   ├── listen_serial.py     UART logger + U-Boot prompt interceptor
│   ├── probe_uart.sh        multimeter/logic-analyzer procedure helper
│   ├── enter_edl.sh         Qualcomm EDL entry (VID switch, driver rebind)
│   └── backup_emmc.sh       multi-method partition-safe backup
├── build/
│   ├── Makefile             kernel + rootfs targets
│   ├── kernel/              mainline / vendor kernel source (git submodule)
│   ├── rootfs/              BusyBox or Alpine minirootfs staging
│   └── toolchain/           cross-gcc / clang install
├── backups/           raw eMMC/UFS dumps go here (git-ignored)
├── logs/              serial captures (git-ignored)
└── notes/             per-session notes, oscilloscope captures, pinouts
```

## Session workflow (recommended)
1. `scripts/identify_device.sh` — records USB + PCI + PCB findings.
2. Open device, photograph PCB, log SoC / PMIC / eMMC / UART pad candidates
   into `notes/pcb-<date>.md`.
3. `scripts/probe_uart.sh` — walk the multimeter procedure to lock TX/RX/GND.
4. `scripts/listen_serial.py --port /dev/ttyUSB0 --baud 115200 --log logs/boot.log`
   with `--interrupt` armed to try to catch the U-Boot prompt.
5. Once bootlog is captured → decide: (a) U-Boot env write, (b) BROM/EDL exploit,
   (c) fastboot unlock. Whichever route, `scripts/backup_emmc.sh` first.
6. Build kernel + rootfs in `build/`, flash via same channel we used to dump.

## Non-negotiables
- **Never** write to eMMC / UFS before we have a complete, verified dump in
  `backups/` with `sha256sum` recorded.
- All destructive commands live behind an explicit `--i-have-a-backup` flag.
- Log every serial session; timestamps + full transcript into `logs/`.
