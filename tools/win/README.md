# Windows EDL helpers for the MSM8916 dongle

One-double-click scripts for the UZ801/UFI003 (Qualcomm MSM8916) dongle.
Device is **unfused** (custom flashing is safe) and EDL is power-cycle recoverable.

## Prereqs (already done once on this box)
- `adb` on PATH (winget platform-tools).
- Python 3.9 with edl deps installed:
  `pip install docopt pyusb pyserial pycryptodome pycryptodomex lxml colorama capstone keystone-engine qrcode "requests<2.33" passlib`
- **Zadig WinUSB** bound to `QHSUSB__BULK` (USB `05C6:9008`). This binding persists,
  so you normally never need Zadig again. If EDL shows status != OK, re-bind with
  `..\edl\Drivers\Windows\zadig-2.8.exe` (Options > List All Devices > pick it > WinUSB > Install).

## Normal flow
1. Dongle plugged in, showing as adb device (`adb devices` = `3126b436`).
2. **`1-enter-edl.bat`**  -> reboots into EDL (9008), waits for WinUSB to bind.
3. **`3-printgpt.bat`**   -> optional, proves Firehose comms + shows partition map.
4. **`2-backup.bat`**     -> full partition dump + SHA256SUMS.txt into `backups\full-<timestamp>\`.
5. **`reboot-normal.bat`**-> leave EDL back to the OS (or just replug).

## Gotchas we hit (baked into the scripts)
- **UTF-8 is mandatory.** edl's progress bar prints `U+2588`; without
  `PYTHONIOENCODING=utf-8` the dump crashes with UnicodeEncodeError partway through.
  `_env.bat` sets it.
- **"Mode detected: error"** = the Firehose loader is wedged (usually after an aborted
  read). Fix: **unplug/replug** the dongle (returns to Android), then `1-enter-edl.bat`.
- `adb reboot edl` is a **one-shot**; a power-cycle returns the dongle to normal Android.
- Loader is auto-selected — device is unfused so any bundled 8916 loader is accepted.

## Emergency restore
`restore.bat "C:\...\backups\full-<timestamp>"` — writes that backup back via its
`rawprogram0.xml`. Prompts YES before writing.
