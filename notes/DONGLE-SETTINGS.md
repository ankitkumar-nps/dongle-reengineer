# Dongle (OpenStick) — Settings & Access Reference

MSM8916 USB LTE dongle, reflashed from stock Android to **OpenStick Debian 13 (trixie)**.
This doc records every setting/credential configured during the flash + bring-up sessions.

---

## 1. Device identity
| Item | Value |
|---|---|
| SoC / board | Qualcomm MSM8916 (Snapdragon 410), **UFI003** variant |
| OS | Debian GNU/Linux 13 (trixie), kernel `6.6.0-msm8916 aarch64` |
| Hostname | `openstick-debian` |
| Flash marker | `/etc/dongle-forge-id` (proof this is our image) |
| Device tree (DTB) | `msm8916-thwc-ufi001c.dtb` (set in `/boot/extlinux/extlinux.conf`) |

## 2. Credentials
| Who | Password |
|---|---|
| `user` (sudo) | `openstick123` |
| `root` | `openstick123` |
| _(original OpenStick default was `user` / `1` — changed this session)_ | |

Sudo is used as `echo openstick123 | sudo -S ...` (or just `sudo` interactively).

## 3. How to reach the dongle (SSH)
| Path | Address | Notes |
|---|---|---|
| **USB gadget** | `ssh user@192.168.5.1` | Always available when plugged into a host over USB (RNDIS). Host side gets `192.168.5.x`. DTB-independent — the reliable fallback. |
| **WiFi (ghost)** | `ssh user@192.168.2.213` | Over the LAN once joined to `ghost`. IP is DHCP (may change — see Tailscale). |
| **Tailscale** | `ssh user@<100.x.y.z>` | After `tailscale up` is authenticated (hostname `dongle-openstick`). Stable across networks. |

SSH server: OpenSSH 10.0p2, `PasswordAuthentication yes`, enabled + active on boot.

## 4. WiFi settings
- **Mode:** STATION (client). AP/hotspot mode does NOT work on this radio (see §7).
- **Network:** SSID `ghost`, WPA2-PSK, password `Me3tings4ever`.
- **NetworkManager profile** (created explicitly — the `nmcli device wifi connect` shortcut
  errored `key-mgmt missing`, so the profile was built field-by-field):
  ```bash
  sudo nmcli connection add type wifi ifname wlan0 con-name ghost ssid ghost
  sudo nmcli connection modify ghost \
       wifi-sec.key-mgmt wpa-psk \
       wifi-sec.psk 'Me3tings4ever' \
       connection.autoconnect yes \
       connection.autoconnect-priority 100
  sudo nmcli connection up ghost
  ```
- **Result:** `wlan0` → `192.168.2.213/24`, gateway `192.168.2.1`, connectivity = full.
- **Autoconnect:** yes (priority 100) — rejoins `ghost` on every boot.

## 5. Firmware / regulatory
- WiFi (WCNSS/pronto) firmware + NV calibration are already on-device via `msm-firmware-loader`
  (from the restored `modem`/`persist` partitions) — nothing to install there.
- `regulatory.db` + `regulatory.db.p7s` copied to `/lib/firmware/` (kernel is built with
  `CONFIG_CFG80211_REQUIRE_SIGNED_REGDB=y`, so the *signed* db from `wireless-regdb` is required).

## 6. Tailscale
```bash
sudo tailscale up --hostname dongle-openstick --accept-dns=false
```
- Installed v1.102.3, `tailscaled` enabled on boot. Auth = interactive login URL (visit in browser).
- After auth: `tailscale ip -4` gives the `100.x` address to SSH to from anywhere.

## 7. Known limitations / gotchas
- **`wcn36xx: hal_delete_sta_self err=7`** repeating in `dmesg` = **benign noise**, not a fault.
- **AP / hotspot mode fails** (`hostapd: Could not set channel for kernel driver`) — a wcn36xx
  limitation. Use STATION mode (join an existing WiFi) or LTE for uplink.
- `iw`, `iwconfig`, `ifconfig` are **not installed**. Use `nmcli` + `ip`, or
  `sudo apt install iw wireless-tools net-tools`.
- No SIM inserted → LTE (`rmnet`) not up yet. WiFi is the only uplink today.

## 8. Command cheat-sheet
```bash
# IP / interfaces
ip -br addr ; ip route ; hostname -I ; nmcli device status
# WiFi scan / status
nmcli radio wifi ; nmcli -f SSID,SECURITY,CHAN,SIGNAL device wifi list
nmcli device wifi rescan
# add / manage WiFi
sudo nmcli device wifi connect "SSID" password "PASS" ifname wlan0   # (shortcut; if it errors, use §4)
nmcli connection show ; nmcli connection up/down "name" ; sudo nmcli connection delete "name"
# test
nmcli networking connectivity ; ping -c3 1.1.1.1 ; ping -c3 google.com
# tailscale
tailscale status ; tailscale ip -4
```

---

## Why did the LAN (WiFi) finally come up?

Short answer: **the WiFi hardware was working the whole time — it just had no network to join.**
"WiFi is ghost" wasn't a driver/firmware failure.

What was actually true, and what changed:

1. **Firmware was never missing.** The WCNSS radio firmware + NV data load from the restored
   `modem`/`persist` partitions via `msm-firmware-loader`; `dmesg` showed the radio booting
   (`WCNSS Version 1.5`, `firmware WLAN version 'WCN v2.0'`). Proof the radio worked: a
   `nmcli device wifi list` **scan returned real nearby APs** (`ghost`, `NOWPURCHASE 2.4G`, …).

2. **The scary error is noise.** `wcn36xx: hal_delete_sta_self err=7` repeats but does not stop
   the radio — station scanning and association work despite it.

3. **What made it look dead:** (a) nobody had brought `wlan0` up or created a connection profile
   (it sat `DOWN` with no config), and (b) attempts to make it an **AP/hotspot failed** because
   wcn36xx can't set an AP channel (`Could not set channel`) — so the "make it broadcast its own
   SSID" path was a dead end and made WiFi seem broken.

4. **The fix that brought the LAN up:** join an existing WiFi as a **client (station)**. We built
   a correctly-formed WPA-PSK NetworkManager profile for `ghost` and activated it — station mode
   succeeds where AP mode fails. DHCP then handed out `192.168.2.213`, and the dongle got full
   internet and became reachable over the LAN.

Supporting changes made along the way (correct **`thwc-ufi001c`** DTB for the UFI003 board, and
installing the signed **`regulatory.db`**) are the right hygiene for this hardware, but the single
decisive action was **connecting as a station with a valid nmcli profile** — not a missing driver.
