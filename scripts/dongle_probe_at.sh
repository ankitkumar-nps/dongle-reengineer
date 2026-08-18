#!/usr/bin/env bash
# dongle_probe_at.sh — expose /dev/ttyUSB* on the 05c6:9091 dongle and query
# who the firmware vendor is via read-only AT commands. Writes NOTHING.
#
# What this does:
#   1. Stops ModemManager (so it stops grabbing cdc-wdm0)
#   2. Unbinds qmi_wwan (so the interfaces are free)
#   3. Loads qcserial + registers 05c6:9091 (so /dev/ttyUSB* appears)
#   4. Probes each ttyUSB port with 'AT' to find the responsive one
#   5. Sends identification queries only  (ATI / AT+CGMI / AT+CGMM / AT+CGMR /
#      AT+CGSN / AT+CFUN? / AT+CPIN? / vendor-specific "who are you" queries)
#
# Reverting to QMI mode later:
#   sudo modprobe -r qcserial ; sudo modprobe qmi_wwan
#   sudo systemctl start ModemManager
set -euo pipefail

[[ $EUID -eq 0 ]] || { echo "run with sudo"; exit 1; }

VID=05c6
PID=9091

echo "[+] stopping ModemManager (temporary; restart at the end if you want)"
systemctl stop ModemManager || true

echo "[+] unbinding qmi_wwan from any 05c6 interfaces"
for d in /sys/bus/usb/drivers/qmi_wwan/*; do
  [[ -e "$d/idVendor" ]] || continue
  if [[ "$(cat "$d/idVendor" 2>/dev/null)" == "$VID" ]]; then
    b=$(basename "$d")
    echo "    unbinding $b"
    echo "$b" > /sys/bus/usb/drivers/qmi_wwan/unbind 2>/dev/null || true
  fi
done
modprobe -r qmi_wwan 2>/dev/null || true

echo "[+] loading qcserial and registering $VID:$PID"
modprobe qcserial
echo "$VID $PID" > /sys/bus/usb-serial/drivers/qcserial/new_id 2>/dev/null || true

echo "[+] waiting for /dev/ttyUSB* to appear"
for i in {1..10}; do
  if ls /dev/ttyUSB* >/dev/null 2>&1; then break; fi
  sleep 0.5
done
ls -la /dev/ttyUSB* 2>&1 || { echo "!! no /dev/ttyUSB* appeared"; exit 2; }

echo
echo "[+] probing each port for AT responsiveness (read-only)"
python3 - <<'PY'
import glob, sys, time
try:
    import serial
except ImportError:
    sys.stderr.write("pyserial missing:  sudo apt install python3-serial\n")
    sys.exit(2)

def send(port, cmd, wait=1.2):
    with serial.Serial(port, 115200, timeout=wait) as s:
        s.reset_input_buffer(); s.reset_output_buffer()
        s.write((cmd + "\r\n").encode()); s.flush()
        time.sleep(wait)
        out = s.read(8192).decode(errors="replace")
        return out.strip()

at_port = None
for p in sorted(glob.glob("/dev/ttyUSB*")):
    try:
        r = send(p, "AT", 0.6)
        marker = "OK" in r
        print(f"  {p}: {'AT-OK' if marker else 'no-OK'}   raw={r!r}")
        if marker and at_port is None:
            at_port = p
    except Exception as e:
        print(f"  {p}: exception {e}")

if not at_port:
    sys.exit("no port answered 'AT' with OK — the firmware may need a wake-up sequence or a different baud")

print(f"\n[+] identification queries on {at_port}")
QUERIES = [
    "ATI",                # generic identify
    "AT+CGMI",            # manufacturer
    "AT+CGMM",            # model
    "AT+CGMR",            # revision
    "AT+CGSN",            # IMEI
    "AT+GMI",             # legacy manufacturer
    "AT+GMR",             # legacy revision
    "AT+CIMI",            # IMSI (needs SIM; harmless if none)
    "AT+CPIN?",           # SIM PIN state
    "AT+CFUN?",           # radio power state
    # vendor-specific "what USB modes do I support" queries — all read-only:
    'AT+CUSBPIDSWITCH=?',       # Fibocom / MobileLink family
    'AT+GTUSBMODE=?',           # Quectel
    'AT+QCFG="usbnet"',         # Quectel Q-series
    'AT^SETPORT?',              # Huawei-derived
    'AT^SYSCFG?',               # Huawei-derived
    'AT!UDUSBCOMP?',            # Sierra
    'AT+FUSBMODE=?',            # Yuga
    'AT+CUFN?',                 # Sierra AirCard
]
for q in QUERIES:
    try:
        r = send(at_port, q, 1.0)
    except Exception as e:
        r = f"(exception: {e})"
    print(f"  >> {q}")
    for line in r.splitlines():
        print(f"       {line}")
    print()
PY

echo
echo "[✓] probe done. paste all the above back and I'll pick the exact mode-switch command."
echo "    ModemManager is still stopped. To restore QMI mode:"
echo "        sudo modprobe -r qcserial ; sudo modprobe qmi_wwan ; sudo systemctl start ModemManager"
