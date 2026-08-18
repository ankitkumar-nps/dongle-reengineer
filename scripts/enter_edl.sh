#!/usr/bin/env bash
# enter_edl.sh — attempt to drop a Qualcomm device into EDL (9008) mode.
# Non-destructive. Tries least-invasive methods first.
set -euo pipefail

log() { printf '[%s] %s\n' "$(date -u +%H:%M:%S)" "$*"; }
need() { command -v "$1" >/dev/null 2>&1 || { log "missing: $1"; return 1; }; }

wait_for_pid() {
  local pid="$1" timeout="${2:-15}"
  local start=$SECONDS
  while (( SECONDS - start < timeout )); do
    if lsusb | grep -q "$pid"; then
      log "detected VID:PID $pid"; return 0
    fi
    sleep 0.5
  done
  return 1
}

show_state() {
  log "USB IDs of interest:"
  lsusb | grep -E "05c6|0e8d|1b8e" || echo "  (none)"
}

show_state

# Method A: rebind kernel driver so /dev/ttyUSB* appears (for AT-command path)
expose_serial() {
  log "attempting to expose /dev/ttyUSB* on 05c6:9091 via qcserial"
  if ! lsmod | grep -q qcserial; then
    sudo modprobe qcserial || { log "modprobe qcserial failed"; return 1; }
  fi
  # unbind qmi_wwan from any 05c6 interfaces so qcserial can claim them
  for d in /sys/bus/usb/drivers/qmi_wwan/*; do
    [[ -e "$d/idVendor" ]] || continue
    if [[ "$(cat "$d/idVendor" 2>/dev/null)" == "05c6" ]]; then
      log "unbinding qmi_wwan from $(basename "$d")"
      echo "$(basename "$d")" | sudo tee /sys/bus/usb/drivers/qmi_wwan/unbind >/dev/null || true
    fi
  done
  echo "05c6 9091" | sudo tee /sys/bus/usb-serial/drivers/qcserial/new_id >/dev/null 2>&1 || true
  echo "05c6 9092" | sudo tee /sys/bus/usb-serial/drivers/qcserial/new_id >/dev/null 2>&1 || true
  sleep 1
  ls -la /dev/ttyUSB* 2>/dev/null || { log "no /dev/ttyUSB* appeared"; return 1; }
}

# Method B: try adb reboot edl
try_adb() {
  need adb || return 1
  adb start-server >/dev/null 2>&1
  if adb devices | grep -qE "device$|recovery$"; then
    log "adb sees device — sending reboot edl"
    adb reboot edl || return 1
    wait_for_pid "05c6:9008" 20
    return $?
  fi
  return 1
}

# Method C: fastboot oem edl
try_fastboot() {
  need fastboot || return 1
  if fastboot devices | grep -q .; then
    log "fastboot sees device — sending oem edl"
    sudo fastboot oem edl || sudo fastboot reboot edl || return 1
    wait_for_pid "05c6:9008" 20
    return $?
  fi
  return 1
}

# Method D: AT command over /dev/ttyUSB* (needs Method A to succeed first)
try_at_command() {
  local port
  port="$(ls /dev/ttyUSB* 2>/dev/null | tail -n1 || true)"
  [[ -n "$port" ]] || return 1
  log "trying AT!BOOTHOLD / AT+FASTBOOT on $port"
  # We just poke; user should watch listen_serial.py in another window.
  {
    printf 'AT\r\n'; sleep 0.5
    printf 'AT!ENTERCND="A710"\r\n'; sleep 0.5
    printf 'AT!BOOTHOLD\r\n'; sleep 0.5
    printf 'AT+FASTBOOT=1\r\n'; sleep 0.5
  } | sudo tee "$port" >/dev/null || true
  wait_for_pid "05c6:9008" 20
}

log "== A. expose /dev/ttyUSB* =="
expose_serial || true
log "== B. adb reboot edl =="
try_adb && { log "IN EDL. run: edl.py printgpt"; exit 0; }
log "== C. fastboot oem edl =="
try_fastboot && { log "IN EDL. run: edl.py printgpt"; exit 0; }
log "== D. AT-command drop =="
try_at_command && { log "IN EDL. run: edl.py printgpt"; exit 0; }

cat <<'EOF'

None of the software paths worked. Remaining options:
  1. Hunt UART pads (scripts/probe_uart.sh), boot device with serial attached,
     interrupt at bootloader, drop to EDL from there.
  2. Short the eMMC CLK / DAT0 line to GND during power-on to force EDL entry.
     Requires PCB reference and steady hands.
  3. Look for a dedicated EDL test point on the PCB (often labeled "TP_EDL",
     "9008", or a lone via). Short to GND while plugging USB.
EOF
exit 1
