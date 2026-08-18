#!/usr/bin/env bash
# dongle_switch_to_rndis.sh — flip MSM8916 dongle from QMI to RNDIS+ADB,
# enable USB tethering so RNDIS bridges to wlan0, verify end-to-end.
#
# Original persist.sys.usb.config is saved to notes/original_usb_config.txt
# Revert with:  adb shell "setprop sys.usb.config $(cat ../notes/original_usb_config.txt)"
set -euo pipefail

USER_HOME="${USER_HOME:-$HOME}"
NOTES="$USER_HOME/dongle-re/notes"
mkdir -p "$NOTES"
# Reserve a URL at https://webhook.site and set WEBHOOK_UUID=<your-uuid>
WEBHOOK_UUID="${WEBHOOK_UUID:-}"
WEBHOOK_URL="${WEBHOOK_UUID:+https://webhook.site/${WEBHOOK_UUID}}"

log() { printf "[%s] %s\n" "$(date -u +%H:%M:%S)" "$*"; }

log "== 1. adb sanity =="
adb devices -l | head -5
CUR=$(adb shell 'getprop persist.sys.usb.config' | tr -d '\r')
log "  current persist.sys.usb.config = $CUR"
if [[ ! -f "$NOTES/original_usb_config.txt" ]]; then
  echo "$CUR" > "$NOTES/original_usb_config.txt"
  log "  saved original → $NOTES/original_usb_config.txt"
fi

log "== 2. flipping to rndis,adb (device will re-enumerate) =="
adb shell 'setprop sys.usb.config rndis,adb'

log "  waiting 6s for USB re-enumeration"
sleep 6
adb kill-server >/dev/null 2>&1 || true
adb start-server >/dev/null
sleep 2
adb wait-for-device
log "  adb reconnected:"
adb devices -l

log "== 3. host-side: what USB device did we get now =="
lsusb | grep 05c6 || log "  05c6 not on the bus (unexpected)"
sleep 2
log "  new network interfaces on the host:"
ip -o link show | grep -Ev "lo:|wlp0s20f3|tailscale0|enxdeadbeef|docker" | head -10

log "== 4. enable USB tethering (bridges RNDIS -> wlan0) =="
# Try the modern svc call first
adb shell 'svc usb setFunction rndis' 2>&1 | tr -d '\r' || true
sleep 1
# On some Android 4.4 forks, tethering must be explicitly turned on
# service call connectivity setUsbTethering(true) — transaction ID varies.
# Enumerate the service so we hit the right one.
log "  connectivity service transactions (looking for setUsbTethering):"
adb shell 'service list' | tr -d '\r' | grep -i connectivity
# Fire the common transaction IDs for setUsbTethering(boolean) on Android 4.4
for tx in 30 31 32 33 34; do
  out=$(adb shell "service call connectivity $tx i32 1 2>&1" | tr -d '\r')
  echo "    tx $tx -> $out" | head -2
done

log "== 5. dhcp the new host-side interface =="
NEWIF=$(ip -o link show | awk -F: '/enx.*: <BROADCAST/ && $2 !~ /enxdeadbeef0001/ {gsub(/^ +/,"",$2); print $2; exit}')
log "  candidate interface: ${NEWIF:-<none>}"
if [[ -n "${NEWIF:-}" ]]; then
  ip link set "$NEWIF" up
  # try DHCP with a short timeout
  timeout 8 dhclient -v "$NEWIF" 2>&1 | tail -6 || log "  dhclient timed out / no DHCP server on the RNDIS bearer"
  ip -o -4 addr show "$NEWIF"
  ip -o route | grep "$NEWIF" || true
fi

log "== 6. what does the dongle side look like =="
adb shell 'netcfg 2>/dev/null | grep -E "rndis|usb|wlan|rmnet0 "' | tr -d '\r'
adb shell 'getprop sys.usb.state' | tr -d '\r'

log "== 7. test JSON POST from the laptop over the new interface =="
if [[ -n "${NEWIF:-}" ]] && ip -o -4 addr show "$NEWIF" | grep -q inet; then
  curl -sS -m 15 --interface "$NEWIF" \
    -H 'Content-Type: application/json' \
    -H 'X-Sent-From: laptop-via-rndis-tether' \
    -d "{\"src\":\"laptop\",\"path\":\"laptop -> RNDIS -> device wlan0 -> internet\",\"ts\":\"$(date -u +%FT%TZ)\"}" \
    -w '\nHTTP:%{http_code} TIME:%{time_total}s\n' \
    "$WEBHOOK_URL"
else
  log "  no interface with IP yet — skipping POST test. Check step 5 output."
fi

log "done. inspect: https://webhook.site/#!/${WEBHOOK_UUID}"
