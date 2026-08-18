# RESEARCH — Bootloader Surface & UART Identification

## 1. Identifying the SoC family from USB alone
When the device is plugged in *without any button held*, its USB VID:PID often
reveals the SoC vendor:

| VID:PID       | Meaning                          | Follow-up tool                              |
|---------------|----------------------------------|---------------------------------------------|
| `05c6:9008`   | Qualcomm EDL (Sahara)            | `edl.py` (bkerler/edl) + Firehose programmer|
| `05c6:9091/2` | Qualcomm HS-USB DIAG (Android up)| `adb`, `QPST`, or coax into EDL             |
| `05c6:900e`   | Qualcomm Fastboot                | `fastboot`                                  |
| `0e8d:0003`   | MediaTek BROM                    | `mtkclient`, `SP Flash Tool`                |
| `0e8d:2000`   | MediaTek Preloader               | `mtkclient` — BROM already handed off       |
| `1b8e:c003`   | Amlogic USB Burn                 | `pyamlboot`                                 |
| `18d1:0d02`   | Rockchip Loader/Maskrom          | `rkdeveloptool`                             |
| `1f3a:efe8`   | Allwinner FEL                    | `sunxi-fel`                                 |
| `2207:*`      | Rockchip vendor                  | `rkdeveloptool`                             |

**Our device shows `05c6:9091` → Qualcomm, DIAG interface exposed.** That means
the stock firmware has already booted; we need to either drop to Sahara mode
(`9008`) or interrupt earlier via UART.

### Getting into Qualcomm EDL (9008)
Options in order of least-destructive:
1. **Vendor command:** on some devices, `adb reboot edl` or a proprietary AT
   command (`AT!BOOTHOLD`, `AT+FASTBOOT=1`, `AT!ENTERCND="A710"` etc.) drops
   to EDL.
2. **Fastboot:** `fastboot oem edl` or `fastboot reboot-bootloader` then hold key.
3. **Deep-sleep / test-point:** short a documented EDL test point on the PCB to
   ground while plugging in USB. Requires PCB reference. This is where our UART
   discovery pays off — the test point is usually near the SoC BGA.
4. **Force via kernel:** write `1` to `/sys/kernel/edl` or the QCA sysfs entry
   (vendor-specific) via root shell.

Once in 9008, `edl.py printgpt` reads the partition table; `edl.py r <part>
<file>` dumps; `edl.py w <part> <file>` flashes — **only** with a matching
Firehose programmer (`prog_firehose_*.mbn`) for this exact SoC.

## 2. MediaTek fallback (if SoC turns out to be MTK)
- Short **CLK line of eMMC** to GND while powering on → SoC fails to load
  preloader → falls back to BROM (`0e8d:0003`).
- `mtkclient` (`bkerler/mtkclient`) handles crypto handshake and dumps.
- Historical exploits: **kamakiri** (BROM USB stack overflow, patched in newer
  SoCs), **amonet** (bootrom code-exec via SPI), **bruteforce** (DA auth key).
- `SP_Flash_Tool` (closed-source vendor) works with scatter files; useful for
  learning partition layout.

## 3. Amlogic fallback (Fire-TV-style S805/S905)
- Hold recovery button (usually inside the AV/audio jack with a paperclip) while
  plugging in USB → `1b8e:c003`.
- `pyamlboot` uploads a bootloader over USB, then eMMC dump via `ums` command.

## 4. UART pad identification procedure

### 4.1 Visual pass
On the PCB, look for a row of **3–4 unpopulated pads** near the SoC, often
labeled `TP1..4`, `J1`, `DBG`, `UART`, `RXD/TXD`, or unmarked. Ground and 1.8/3.3V
rails are usually a wide plane and a via cluster; the two remaining are TX/RX.

### 4.2 Multimeter probing (device UNPOWERED)
1. Set multimeter to **continuity**.
2. Probe each pad against a known ground (USB shell, shield can, large plane).
   The one that beeps continuously = **GND**. Mark it.
3. Set to **DC voltage, 20V range**. Power the device.
4. Probe remaining pads against GND.
   - Steady **1.8V or 3.3V** = VCC rail (don't feed this to your adapter).
   - **Idle high** at 1.8V/3.3V that dips/flickers during boot = **TX** (device
     transmitting). Watch it for 20s during power-up — dips are the giveaway.
   - **Idle high** but *dead flat* = **RX** (device is listening; nothing to
     transmit until we send).

### 4.3 Logic-analyzer / scope refinement
Once TX candidate is picked, capture with a cheap logic analyzer (Saleae clone,
`sigrok-cli --driver fx2lafw --channels D0 --samples 5M --output-file boot.sr`).
Autodetect baud with PulseView's UART decoder. Common bauds: 115200, 921600,
1500000, 3000000 (Qualcomm often 115200; MTK often 921600; Amlogic 115200).

### 4.4 Voltage-level safety
- If VCC probe reads **1.8V**: use a **1.8V-capable** USB-UART (FT232H with VCCIO
  tied to 1.8V, or CP2102N with level shifter). A 3.3V FTDI will *sort of* work
  reading TX but its 3.3V output on RX may damage the SoC pin.
- Always share GND between adapter and device **first**, before TX/RX.
- **RX↔TX crossed**: adapter TX → device RX, adapter RX → device TX.

### 4.5 First serial session
`scripts/listen_serial.py --port /dev/ttyUSB0 --baud 115200 --autobaud --log
logs/first-boot.log`. If garbage → try 921600, 1500000. Once bootlog is clean,
re-run with `--interrupt-uboot` to hammer `<space>` / `Ctrl-C` / vendor magic
keys (`abcd`, `mmc`, `fastboot`) during the U-Boot delay window.

## 5. Known U-Boot escape hatches
- Any keypress during "Hit any key to stop autoboot" — obvious but blocked on
  hardened builds.
- `CONFIG_AUTOBOOT_STOP_STR` — some vendors accept a magic string not shown in
  the prompt. Try: `abcd`, `uboot`, `enter`, `debug`, vendor short name.
- **Env-poisoning:** if U-Boot autoboots but shell is available on rescue image,
  writing to `/dev/mtdblockN` or `/proc/mtd` env partition can persistently
  change `bootcmd`.
- **CVE-2022-30767 / -33967** and family — U-Boot NFS/FIT parser overflows,
  useful when a network stack is exposed at U-Boot.

## 6. Post-shell hardening
Once we own U-Boot:
1. `mmc read`/`mmc write` becomes our transport.
2. Set `bootargs` to `console=ttyMSM0,115200 init=/bin/sh` for a rescue shell.
3. Verify with `printenv` before `saveenv` (irreversible on some devices).

## 7. Reference reading
- postmarketOS wiki → "Porting" section (SoC-agnostic method).
- `bkerler/edl` README — Qualcomm Firehose loader docs.
- `bkerler/mtkclient` README — MediaTek BROM protocol.
- `pyamlboot` README — Amlogic USB Burn.
- U-Boot mainline docs, `doc/README.autoboot`.
- xda-developers device sub-forums (search by exact model on the sticker).
