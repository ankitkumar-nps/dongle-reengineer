#!/usr/bin/env bash
# identify_device.sh — probe attached USB devices and suggest next tools.
# Read-only. Safe to run repeatedly.
set -euo pipefail

ts() { date -u +"%Y-%m-%dT%H:%M:%SZ"; }
say() { printf '[%s] %s\n' "$(ts)" "$*"; }

LOG_DIR="$(dirname "$0")/../logs"
mkdir -p "$LOG_DIR"
OUT="$LOG_DIR/identify-$(date +%Y%m%d-%H%M%S).log"

{
  say "== lsusb =="
  lsusb || true
  echo
  say "== lsusb -t (topology) =="
  lsusb -t || true
  echo
  say "== /dev serial nodes =="
  ls -la /dev/ttyUSB* /dev/ttyACM* /dev/serial/by-id/ 2>/dev/null || echo "(none)"
  echo
  say "== kernel modules of interest =="
  lsmod | grep -E "qcserial|qmi_wwan|option|cdc_acm|cdc_ether|rndis_host|ftdi_sio|cp210x|ch34" || true
  echo
  say "== recent USB dmesg (needs sudo for full log) =="
  (dmesg 2>/dev/null | tail -60 | grep -iE "usb|serial|qmi|cdc|edl|sahara|firehose|preloader|brom|amlogic" ) || echo "(dmesg unreadable — try: sudo dmesg | tail)"
  echo
  say "== udevadm on Qualcomm PIDs =="
  for d in /sys/bus/usb/devices/*; do
    if [[ -r "$d/idVendor" && "$(cat "$d/idVendor")" == "05c6" ]]; then
      say "found Qualcomm at $d"
      cat "$d/idVendor" "$d/idProduct" "$d/manufacturer" "$d/product" "$d/serial" 2>/dev/null || true
      ls "$d" | grep -E "^[0-9]" | while read -r ifc; do
        [[ -f "$d/$ifc/bInterfaceClass" ]] && printf "  iface %s: class=%s sub=%s proto=%s driver=%s\n" \
          "$ifc" "$(cat "$d/$ifc/bInterfaceClass")" "$(cat "$d/$ifc/bInterfaceSubClass")" \
          "$(cat "$d/$ifc/bInterfaceProtocol")" "$(basename "$(readlink -f "$d/$ifc/driver" 2>/dev/null)" 2>/dev/null || echo none)"
      done
    fi
  done
  echo
  say "== fastboot / adb visibility =="
  command -v fastboot >/dev/null && fastboot devices || echo "fastboot: (not installed)"
  command -v adb >/dev/null && (adb start-server >/dev/null 2>&1; adb devices) || echo "adb: (not installed)"
  echo
  say "== suggestions =="
  if lsusb | grep -q "05c6:9008"; then
    echo "  * Qualcomm EDL (Sahara) detected — install edl.py:  pip install --user edl"
    echo "    Then: edl.py printgpt   (needs matching Firehose programmer .mbn)"
  elif lsusb | grep -q "05c6:9091\|05c6:9092"; then
    echo "  * Qualcomm HS-USB DIAG — device is booted normally."
    echo "    Next: try 'adb reboot edl', vendor AT commands, or hunt UART pads."
    echo "    qmi_wwan will grab this device; to expose /dev/ttyUSB* run:"
    echo "        sudo modprobe -r qmi_wwan"
    echo "        sudo modprobe qcserial"
    echo "        echo 05c6 9091 | sudo tee /sys/bus/usb-serial/drivers/qcserial/new_id"
  elif lsusb | grep -q "0e8d:0003\|0e8d:2000"; then
    echo "  * MediaTek BROM/Preloader — use mtkclient (github: bkerler/mtkclient)."
  elif lsusb | grep -q "1b8e:c003"; then
    echo "  * Amlogic USB Burn mode — use pyamlboot."
  else
    echo "  * No known SoC loader ID. Device likely running vendor OS."
    echo "    Physically inspect PCB for UART pads; use scripts/probe_uart.sh."
  fi
} | tee "$OUT"

echo
say "log saved: $OUT"
