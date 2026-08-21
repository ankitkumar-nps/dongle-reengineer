# Session Context — Dongle Re-engineering (as of 2026-08-18)

## ★★ UPDATE 2026-08-21 (session 3): OPENSTICK DEBIAN FLASHED & BOOTING ★★
The dongle now runs mainline Debian. Flash complete, verified, device boots and is reachable.

**What we did this session:**
- Confirmed the OpenStick build was already complete in WSL Ubuntu (`~/OpenStick-Builder/files/`,
  8 images). Staged to `build/out/openstick/` via `tools/win/stage-openstick-images.bat`.
- EDL flash of lk2nd + boot-erase, then fastboot flash of the full image, then radio/IMEI
  restore from `backups/full-20260818/`. All partitions wrote OKAY. Device rebooted into OpenStick.
- **VERIFIED it's our build:** `Debian GNU/Linux 13 (trixie)`, kernel `6.6.0-msm8916 aarch64`,
  hostname `openstick-debian`. SSH (OpenSSH 10.0p2 Debian) enabled+active. Planted marker
  `/etc/dongle-forge-id` on the device as a permanent flash fingerprint.

**HOW TO REACH IT (works now, over the USB gadget):**
- Windows gets `192.168.5.242` on the RNDIS "Ethernet 5"; dongle = `192.168.5.1`.
- `ssh user@192.168.5.1` (or root) — **password set to `openstick123`** this session
  (was OpenStick default `user`/`1`). PasswordAuthentication enabled.
- Non-interactive from WSL: `tools/wsl-dongle-ssh.sh` / `wsl-dongle-config.sh` (sshpass).

**GOTCHAS learned this session (reusable):**
- **Firehose re-init:** the FIRST edl.py op after a fresh `adb reboot edl` uses correct 512-byte
  sectors; a SECOND edl.py invocation reconnecting to the resident loader gets a bogus
  "Sector size in XML 4096 does not match disk sector size 512 / No storage drive number" and
  the op SILENTLY no-ops (our first `e boot` printed "Erased" but didn't). FIX: make each critical
  edl op the first op after a fresh `adb reboot edl`. Also always run `python -u` — edl stdout is
  block-buffered to a file, so a working write looks hung until it exits.
- **lk2nd fastboot on Windows is unusable with Zadig WinUSB:** device enumerates as `18D1:D00D`
  but Google fastboot (37.0.1) + libusb can't open it (Zadig sets a generic interface GUID, not the
  Android one). SOLUTION THAT WORKED: `usbipd-win` (`winget install dorssel.usbipd-win`) →
  `usbipd bind --busid <id>` (elevated, UAC) → keep a WSL2 session alive (`wsl -- sleep 900`) →
  `usbipd attach --wsl` → flash with WSL's Linux fastboot (`tools/wsl-flash-openstick.sh`). Flawless.

**OPEN ITEM — WiFi is "ghost":** `wlan0` comes up but `wcn36xx` throws
`hal_delete_sta_self response failed err=7` and nmcli hotspot fails. Root cause: (a) DTB is the
default `msm8916-yiming-uz801v3.dtb` but our board is **UFI003** (wants `thwc-ufi001c`, NOT present
in this image), and (b) `/lib/firmware/wlan/prima/` NV firmware is missing. Next session: add the
UFI DTB + WCNSS/prima firmware, or drive uplink over LTE (needs SIM) instead. USB-gadget SSH works
meanwhile.

## ★ UPDATE 2026-08-18 (session 2): EDL IS LIVE, DEVICE IS UNFUSED, BACKUP TAKEN ★
The big blockers are cleared. We are now in EDL and can read/write the dongle.

**Verified this session (via bkerler edl over Firehose):**
- **Secure boot: UNFUSED.** edl reports *"Possibly unfused device detected, so any
  loader should be fine"*. → We can flash custom `aboot`/`boot`/OpenStick with **no
  signature-check brick risk**. This is the green light for Option B.
- HWID `0x007050e100000000`, MSM_ID `0x007050e1`, **MSM8916**, PK_HASH `cc3153a8...`,
  Serial `0x25d9732d`. Loader auto-picked from bundled 8916 loaders (unfused = any works).
- eMMC ~**3.8 GB** (`0xe9000000`, sectors `0x748000`). Standard MSM8916 GPT, Lun 0.
  Partitions: modem, sbl1(+bak), aboot(+bak), rpm(+bak), tz(+bak), hyp(+bak), pad,
  modemst1/2, misc, fsc, ssd, splash, DDR, fsg, sec, **boot (16MB @0x0c18c000)**,
  system (800MB), persist, cache, recovery, userdata (2.6GB).
- **Full backup taken** → `backups/full-20260818/` (all partitions + `rawprogram0.xml`
  + `SHA256SUMS.txt`). This is the restore image; charter gate satisfied → writes allowed.

**Environment / procedure that WORKS (reusable):**
- Toolchain: `tools/edl` (bkerler) + Python 3.9. Deps installed WITHOUT the repo's
  requirements.txt pins (too new for py3.9): `docopt pyusb pyserial pycryptodome
  pycryptodomex lxml colorama capstone keystone-engine qrcode "requests<2.33" passlib`.
- **Zadig 2.8** (`tools/edl/Drivers/Windows/zadig-2.8.exe`) bound **WinUSB** to
  `QHSUSB__BULK` (`05C6:9008`). Binding PERSISTS across replugs — normally one-time.
- Enter EDL: `adb reboot edl` (one-shot; power-cycle returns to Android).
- **GOTCHA #1 — UTF-8 mandatory:** edl's progress bar prints `U+2588` block glyphs;
  without `PYTHONIOENCODING=utf-8` the dump CRASHES mid-read (UnicodeEncodeError on
  cp1252). First backup died this way; fixed by the env var.
- **GOTCHA #2 — "Mode detected: error":** after an aborted read the Firehose loader
  wedges and Sahara can't re-init over USB. Fix: **unplug/replug** the dongle (→ back to
  Android), then `adb reboot edl` again. `edl reset` does NOT clear a wedged loader.
- **Reusable one-click helpers written:** `tools/win/` — `1-enter-edl.bat`,
  `3-printgpt.bat`, `2-backup.bat` (timestamped dump + sha256), `reboot-normal.bat`,
  `restore.bat`, `_env.bat`, `README.md`. All embed the UTF-8 fix + recovery notes.

**Next:** flash OpenStick Debian (or root stock Android as fallback), then python that
reads the sensor and HTTP-POSTs JSON to the ThingsBoard URL over the dongle's own uplink
(WiFi now, LTE once a SIM is in). Goal per user: a "soul device" — just read → POST JSON
to a specified URL, NO Pi.

### DECISION (session 2): BUILD a tailored OpenStick image (not prebuilt)
User chose **build a tailored image** via **kinsamanka/OpenStick-Builder** so it becomes
our reproducible golden "dongle-forge" image. Keep the other two routes as documented
**fallbacks for later exploration:**
- Fallback 1: wvthoog prebuilt `openstick-uz801-v3.0.zip` (fast, but board is UFI003 not
  confirmed = UZ801 v3.0 → possible DTB boot-loop, recoverable from our backup).
- Fallback 2: root stock Android via EDL (patch boot, unlock ttyHSL0) — lighter, keeps
  Android 4.4, no repartition.

**Build host:** local **WSL `Ubuntu` = 26.04** (4 cores, 941G free, passwordless sudo,
internet OK). NOTE builder targets Ubuntu **22.04** → expect package/toolchain drift on
26.04; debootstrap rootfs step is host-version-independent, toolchain/deps steps may need
fixes (fall back to a jammy chroot if needed). `pi5` was unreachable (ssh timeout) so WSL
is the host.

**Builder facts:** `git clone --recurse-submodules`, `sudo ./build.sh` (or step scripts:
install_deps → build_hyp_aboot → extract_fw → debootstrap → build_gt → build_images).
No Docker/QEMU needed. Outputs to `files/`: aboot.mbn hyp.mbn rpm.mbn sbl1.mbn tz.mbn
boot.bin rootfs.bin gpt_both0.bin. **Flash order (EDL):** w aboot → (e boot; reset to
fastboot) → flash gpt/bootloaders/boot/rootfs via fastboot → **restore modem+persist from
our backup** → reboot. Radio/IMEI partitions already safe in backups/full-20260818/.
**Variant/DTB is a post-install edit** of `/boot/extlinux/extlinux.conf` `fdt` line;
candidates incl. `thwc-ufi001c` (UFI family, likely closest to our UFI003),
`yiming-uz801v3` (default), `thwc-uf896`, `jz01-45-v33`, `fy-mf800`.

---

## TL;DR
Whitebox **Qualcomm MSM8916 LTE MiFi dongle** (05c6:9091), owned by us, being
re-engineered into a **standalone cellular/WiFi IoT gateway** (read RS485/serial →
push JSON to ThingsBoard from the dongle itself, no Pi). Repo:
`C:\Users\NowPurchase\dongle-reengineer` → github.com/ankitkumar-nps/dongle-reengineer.

## Chosen direction
**Option B — Standalone LTE/WiFi gateway** (device does the whole job).
Rejected Option A (use it only as a 4G backhaul for a Pi) — hardware can do more.
No SIM inserted yet; onboard WiFi can serve as the uplink for bring-up/testing.

## Device facts (confirmed over ADB this session)
| Item | Value |
|---|---|
| SoC | Qualcomm MSM8916 / Snapdragon 410, quad Cortex-A53, 32-bit |
| Board | `msm8916_32_512` (512 MB RAM) |
| OS | Android 4.4.4 KitKat, **userdebug**, test-keys |
| Kernel | Linux **3.10.28** SMP PREEMPT (built 2022-01-09) |
| Baseband | **UFI003 v03** 20221124, Qualcomm RIL 1.0, rild running |
| USB id | `05c6:9091` composite = DIAG + serial_smd + rmnet_bam + ADB |
| USB gadget cfg | `diag,serial_smd,rmnet_bam,adb` (switchable to rndis) |
| ADB | authorized out-of-box, **shell user (uid 2000)**, groups incl. `inet` |
| Storage | `/data` 1.7G (1.6G free), `/system` 775M, writable by shell in `/data` |
| **Uplinks** | onboard **WiFi `wlan0`** + **LTE modem** (two independent paths) |
| **Serial-in** | hardware UART **`/dev/ttyHSL0`** (perms `crw------- root root`) |
| Net ifaces | wlan0, rmnet0-7, rmnet_data0-7, r_rmnet_data*, p2p0, dummy0, ifb* |

## The blocker: we have shell, NOT root
- `/dev/ttyHSL0` is **root-only** → shell cannot open the serial port to read meter
  data. This is the single thing standing between us and Option B.
- `adb root` is **vendor-locked**: returns
  `adbd can not run as root because of error password` (OEM patched adbd — needs a
  token/password, despite ro.debuggable=1).
- No `su` binary present.
- Network egress as shell already works (`inet` group) — so *pushing* to ThingsBoard
  needs no root; only *reading the physical UART* does.

## Root plan: EDL (Qualcomm 9008 / Sahara+Firehose)
Chosen because MSM8916 EDL is the clean, reversible route and repo already scaffolds it.

**Non-destructive order (charter rule: no write before a verified full dump):**
1. Prep toolchain on Windows: `pip install edlclient` (done this session), Zadig to
   bind WinUSB/libusb to the `05c6:9008` port (one-time manual GUI step).
2. Enter EDL: try `adb reboot edl` first (reversible; power-cycle exits EDL).
   Fallbacks: `fastboot oem edl`, AT `AT!BOOTHOLD`/`AT+FASTBOOT=1`, PCB test point.
3. `edl printgpt` — read partition table (safe).
4. `edl r boot boot.img` + full partition backup → `backups/`, record `sha256sum`.
5. Patch `boot.img` **offline**: unpack ramdisk → set `ro.secure=0` /
   `ro.adb.secure=0` in default.prop and/or drop `su` + patch adbd, repack.
6. **Only then** `edl w boot boot_patched.img`. Keep original as restore image.

**Risk / unknown:** secure-boot fuse state is unreadable (this stripped build doesn't
populate `ro.boot.flash.locked` / `verifiedbootstate`). If boot is signature-enforced,
a patched boot won't boot → restore original via EDL (recoverable as long as EDL
stays reachable). Also need a firehose loader accepted by this device (edlclient
bundles generic 8916 loaders; OEM signed programmer may be required).

## Toolchain / environment
- Windows 11, `C:\Users\NowPurchase`. Python 3.9.13, git, adb (winget platform-tools).
- Repo scripts are **Linux bash** (lsusb/modprobe/edl.py) — on Windows we use
  `edlclient` (`edl` CLI) instead; Zadig replaces the driver-rebind steps.
- Alternative: move dongle to a Linux host (Pi) where `edl.py` + libusb "just work"
  and the repo bash scripts run natively — smoother but needs physical replug.
- GitHub: repo already pushed. ⚠️ `gh` token for `ankitkumar-nps` is invalid; pushing
  needs re-auth (only `ankit9572598628` currently authed).

## Immediate next action
Enter EDL via `adb reboot edl`, Zadig-bind the 9008 port, `edl printgpt`, then dump
`boot`. Physical: user may need to confirm/hold nothing (reboot edl is software) — if
that fails, locate a PCB EDL test point.

## Live hardware recon addendum (serial-in + cellular + host)
**Correction:** a pasted "root acquired / uid=0 / ro.secure=0 / 3.3G free" state did NOT
match this device. Live check: `id`=uid=2000(shell), `ro.secure`=1, `/data` 1.6G free,
`rmnet_data0` DOWN, `gsm.sim.state`=ABSENT. **Still shell, not root. No SIM.**

- **USB-serial converter drivers: NOT present.** `/sys/bus/usb-serial/drivers` = only
  `qc_csvt`. No cp210x/ftdi_sio/pl2303/ch341/usbserial `.ko` in `/system/lib/modules`.
  → A USB-RS485 adapter (CP210x/FTDI) will NOT work without cross-compiling the matching
  `.ko` against this exact 3.10.28 kernel and insmod-ing it (needs root + kernel source).
- **USB host/OTG:** controller `msm_hsusb`, `otg_state=b_peripheral` (device mode). OTG
  framework exists but the single micro-USB is the peripheral uplink — being a USB host
  needs mode-switch + external power + OTG adapter, and gives up the PC/uplink port.
- **➜ Preferred serial-in path = onboard hardware UART `/dev/ttyHSL0`** (`msm_serial_hsl`,
  built-in) wired to an **RS485 transceiver (MAX485/MAX3485)** on the PCB UART pads.
  Avoids the missing converter drivers AND the USB-host problem. Needs: root (to open
  ttyHSL0) + solder to UART pads + a transceiver.
- **Cellular:** SIM ABSENT → attach untestable now. AT channels present (`/dev/smd7/8`
  typical) but root-gated. RIL running. Need a data SIM + root to bring up `rmnet_data0`.

## Execution roadmap (ties to our Pi/Spectro gateway program)
Context: our standard product = **Pi gateway cards flashed by the Spectro IoT Flasher**
(pigateway-forge). A Pi = compute+Linux+easy drivers, but needs separate power + separate
site internet (LAN/WiFi/captive-portal) — the #1 recurring field pain. **This dongle is a
candidate next-gen gateway that collapses compute + modem + enclosure into one sealed,
self-powered stick with its OWN cellular uplink.**

- **Phase 0 — Recon (DONE):** shell-only; serial-in = onboard UART; no USB-RS485; no SIM.
- **Phase 1 — ROOT (next):** EDL route → own root → unlock `ttyHSL0`, insmod drivers,
  switch USB gadget to rndis, drive modem.
- **Phase 2 — Prove the pipe:** bench PoC — read Modbus (UART+MAX485, or synthetic first)
  → push JSON to ThingsBoard over WiFi. Validates Option B end-to-end.
- **Phase 3 — Cellular:** insert data SIM, RIL/QMI attach, autonomous uplink over LTE.
- **Phase 4 — Productize:** bake a reproducible patched image; build a **"dongle-forge"
  flasher** (the EDL analog of the Spectro Pi flasher) to mass-flash dongles the same way
  we flash Pis. Field pilot at one site.

## Softer-root investigation (RESULT: none on our locked variant → EDL is the community path)
Device is the mainstream **UZ801 / 4G-UFI MSM8916 stick** (OpenStick, u0d7i/uz801, theXappy,
many CN blogs). Findings:
- Some variants ship adb-root; **ours is LOCKED** (uid 2000, no su, adbd "error password").
- Web-portal trick `http://192.168.100.1/usbdebug.html` (admin/admin, AP `4G-UFI-XX` key
  `1234567890`) only **enables adb** (we already have it) — NOT root. Unreachable now anyway:
  no `4G-UFI` AP broadcasting, and **no httpd listening** (only `10242/tcp`, `54321/udp`
  vendor daemons). No `adb forward` web route.
- **Conclusion:** on the locked variant the community root method IS EDL — but de-risked by
  PUBLISHED firehose loaders + PREBUILT images (not hand-patching). `tools/edl` (bkerler) is
  cloned with the Loaders submodule (has 8916 loaders).

### Strategic pivot unlocked by EDL: flash OpenStick Debian, not just root Android
OpenStick flashes full **mainline Debian/Linux** via EDL → dongle becomes a **"Pi Zero W with
built-in LTE"**: apt + python3 + pymodbus + systemd (our energy-meter-scripts stack runs as-is),
built-in cp210x/ftdi (USB-RS485 problem gone), full root, ttyHSL0 open, USB-mode control.
Collapses Pi + Spectro-flash + separate 4G router into ONE sealed ~$20 stick, flashed once.
"dongle-forge" flasher = direct analog of the Spectro Pi flasher.

## SIM note
uz801 v3.0 has a known **SIM-swap → reboot-loop** issue (no-flash fix documented on CN blogs).
As of last check SIM still reads ABSENT (uptime ~39min, no reboot) — reseat / power-cycle to detect.

## Open decisions
- Do EDL on Windows (device stays put, needs Zadig) vs. on a Linux/Pi host (needs
  replug, no Zadig). Currently proceeding on **Windows**.
- Whether to first web-search this exact UFI003 board for a known softer root before
  EDL surgery (could save effort; user opted to proceed with EDL).
