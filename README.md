# dongle-reengineer

Repository of tools and notes for legitimately reverse-engineering a whitebox
Qualcomm-based USB dongle so it can be used as a headless Linux/Android
device — installing a lightweight OS, enabling RNDIS/USB-tether, and sending
JSON data out to the internet through it.

Everything here is homebrew-class work of the kind that projects like
postmarketOS, Armbian, and LineageOS do daily. Target hardware must be **owned
by the operator**.

## What the dongle turned out to be

Investigation with `adb` + `mmcli` + sysfs identified the specific hardware:

| Property | Value |
|---|---|
| SoC | Qualcomm **MSM8916** (Snapdragon 410, quad Cortex-A53) |
| Board | `msm8916_32_512` (32-bit build, 512 MB RAM) |
| OS | Android 4.4.4 KitKat (API 19) |
| Build fingerprint | `qcom/msm8916_32_512/msm8916_32_512:4.4.4/KTU84P/eng.libinglin.20220109:userdebug/test-keys` |
| USB VID:PID | `05c6:9091` (Qualcomm composite: DIAG + serial + RmNet + ADB) |
| ADB | userdebug, authorized out-of-the-box (shell user, no root without password) |
| Firmware author | `libinglin` — Chinese Qualcomm reference build |
| Supported USB functions | `f_rndis`, `f_rndis_qc`, `f_ecm`, `f_ecm_qc`, `f_ncm`, `f_usb_mbim`, `f_diag`, `f_rmnet`, `f_serial`, `f_mtp`, `f_ptp`, `f_mass_storage`, `f_gps`, `f_ffs` |
| Cellular firmware | UFI003 v03, 20221124 build, LTE bands 1/3/5/8/38/39/40/41 |

## Repository layout

```
dongle-re/
├── CLAUDE.md                        project charter + working notes
├── RESEARCH.md                      UART-pad ID procedure + SoC/exploit map
├── README.md                        (this file)
├── scripts/
│   ├── identify_device.sh           read-only USB / driver probe
│   ├── probe_uart.sh                walk-through UART pad ID with a multimeter
│   ├── listen_serial.py             UART logger, autobaud, U-Boot abort hammer
│   ├── enter_edl.sh                 Qualcomm EDL entry (non-destructive)
│   ├── backup_emmc.sh               multi-channel partition backup (edl/fb/adb/UART)
│   ├── rndis_nat_up.sh              laptop-side NAT for an RNDIS gadget
│   ├── rndis_dnsmasq_up.sh          laptop-side DNS forwarder (no DHCP)
│   ├── verify_nat_endtoend.sh       netns simulation to prove the NAT path
│   ├── watch_webhook.py             live-tail webhook.site request stream
│   ├── dongle_probe_at.sh           / _v2 / _v3 — expose /dev/ttyUSB* and try AT
│   ├── dongle_adb_up.sh             install adb + connect to the dongle
│   ├── dongle_switch_to_rndis.sh    flip the dongle from QMI to RNDIS+ADB
│   └── pi_send_over_internet.py     (companion) Pi Zero gadget config
├── build/
│   ├── Makefile                     mainline kernel + BusyBox rootfs targets
│   ├── enable_console.sh            trim .config for headless serial console
│   ├── rootfs-init.sh               minimal BusyBox init
│   └── README.md                    build instructions
├── backups/                         raw partition dumps (git-ignored)
├── logs/                            serial + probe captures (git-ignored)
└── notes/                           PCB photos, per-session notes
```

## Quick recipes

### Discover what's attached
```
bash scripts/identify_device.sh
```

### Get an AT shell / ADB shell on the dongle
```
sudo bash scripts/dongle_adb_up.sh   # installs adb + unbinds qcserial from ADB iface
adb shell
```

### Switch the dongle from QMI to RNDIS + USB tethering
```
export WEBHOOK_UUID=<your webhook.site UUID>
sudo bash scripts/dongle_switch_to_rndis.sh
```

### Make an RNDIS gadget on your laptop reach the internet
```
sudo bash scripts/rndis_nat_up.sh          # NAT (IPv4 forward + MASQUERADE)
sudo bash scripts/rndis_dnsmasq_up.sh      # DNS-only forwarder for gadget
```

### End-to-end webhook test
1. Reserve a URL at https://webhook.site — copy the UUID
2. `export WEBHOOK_UUID=<uuid>`
3. `python3 scripts/watch_webhook.py $WEBHOOK_UUID` (live tail)
4. `sudo bash scripts/verify_nat_endtoend.sh $WEBHOOK_UUID` (netns simulation)

## Environment variables the scripts read

| Var | Where used | Meaning |
|---|---|---|
| `WEBHOOK_UUID` | switch/verify/watch | webhook.site UUID for POST inspection |
| `PI_HOST`      | pi_send_over_internet.py | Pi Zero IP (default `192.168.7.1`) |
| `PI_USER`      | pi_send_over_internet.py | Pi Zero SSH user |
| `PI_PASS`      | pi_send_over_internet.py | Pi Zero SSH password (**required**) |
| `LAPTOP_IP`    | pi_send_over_internet.py | Laptop RNDIS-side IP (default `192.168.7.34`) |
| `RNDIS_IF`     | rndis_nat_up.sh | Laptop's RNDIS iface (default `enxdeadbeef0001`) |
| `WAN_IF`       | rndis_nat_up.sh | Laptop's uplink (default `wlp0s20f3`) |

## Not included / intentionally out of scope

- No proprietary Qualcomm Firehose programmer files (`prog_firehose_*.mbn`)
- No vendor closed-source blobs
- No exploit code targeting hardware you don't own
- No credentials or captured traffic — logs/ and backups/ are git-ignored

## License

MIT — see `LICENSE`.
