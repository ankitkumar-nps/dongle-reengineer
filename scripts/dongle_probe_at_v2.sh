#!/usr/bin/env bash
# dongle_probe_at_v2.sh — harder AT probe: multi-baud, autobaud training,
# DTR/RTS toggling, both line endings, longer idle listen. Still read-only.
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "run with sudo"; exit 1; }

# Ensure ports are up (idempotent)
systemctl stop ModemManager 2>/dev/null || true
for d in /sys/bus/usb/drivers/qmi_wwan/*; do
  [[ -e "$d/idVendor" ]] || continue
  [[ "$(cat "$d/idVendor" 2>/dev/null)" == "05c6" ]] || continue
  echo "$(basename "$d")" > /sys/bus/usb/drivers/qmi_wwan/unbind 2>/dev/null || true
done
modprobe qcserial 2>/dev/null || true
echo "05c6 9091" > /sys/bus/usb-serial/drivers/qcserial/new_id 2>/dev/null || true
sleep 1

ls -la /dev/ttyUSB* 2>&1 | head -6
echo

python3 - <<'PY'
import glob, sys, time
try:
    import serial
except ImportError:
    sys.exit("pyserial missing: sudo apt install python3-serial")

BAUDS = [115200, 9600, 921600, 460800, 230400, 57600, 38400, 4800]
PORTS = sorted(glob.glob("/dev/ttyUSB*"))

def try_port(port, baud, eol, wake=True):
    """Return (raw_reply, printable_chars_ratio)."""
    with serial.Serial(port, baud, timeout=1.5, rtscts=False, dsrdtr=False) as s:
        # Toggle DTR/RTS in case firmware needs it as a "you are connected" hint
        s.dtr = True; s.rts = True; time.sleep(0.05)
        s.reset_input_buffer(); s.reset_output_buffer()
        if wake:
            # autobaud training: many Qualcomm firmwares lock onto baud after
            # a few "AT<CR>" characters. Send 3 quick ATs first.
            for _ in range(3):
                s.write(b"AT" + eol); s.flush(); time.sleep(0.08)
        # give the port a beat to answer
        time.sleep(0.6)
        s.reset_input_buffer()
        s.write(b"ATE1" + eol); s.flush(); time.sleep(0.3)
        s.write(b"ATI" + eol); s.flush(); time.sleep(0.9)
        data = s.read(8192)
    if not data:
        return b"", 0.0
    printable = sum(1 for b in data if 32 <= b < 127 or b in (9,10,13))
    return data, printable / len(data)

def listen_only(port, baud, seconds=2.5):
    try:
        with serial.Serial(port, baud, timeout=seconds) as s:
            time.sleep(seconds)
            return s.read(8192)
    except Exception as e:
        return f"exc: {e}".encode()

print("=== Phase 1: bang each port at every baud, look for anything printable ===")
best = {}
for p in PORTS:
    for baud in BAUDS:
        for eol_name, eol in [("CRLF", b"\r\n"), ("CR", b"\r")]:
            try:
                data, ratio = try_port(p, baud, eol)
            except Exception as e:
                data, ratio = f"exc: {e}".encode(), 0
            has_ok = b"OK" in data
            has_any_alpha = any(c.isalpha() for c in data.decode(errors="ignore"))
            tag = ("OK" if has_ok else ("TXT" if has_any_alpha else "--"))
            if data or has_ok:
                print(f"  {p} @ {baud:>7d} {eol_name:>4s}  [{tag}]  ratio={ratio:.2f}  "
                      f"raw={data[:120]!r}")
            if has_ok and p not in best:
                best[p] = (baud, eol_name, eol, data)

print()
print("=== Phase 2: passive listen — is anything spontaneously talking? ===")
for p in PORTS:
    for baud in (115200, 921600):
        data = listen_only(p, baud, seconds=1.8)
        if data.strip():
            print(f"  idle {p} @ {baud}: {data[:200]!r}")

if not best:
    print()
    print("No AT-OK on any port/baud combination.")
    print("Interpretation candidates:")
    print("  * The AT port is not exposed by this firmware (some UFI dongles hide it")
    print("    until a specific unlock sequence is sent to the DIAG port).")
    print("  * The port ordering is different (iface 1 is the CDC-ACM AT one; check")
    print("    /sys/class/tty/ttyUSB*/device/interface for identification).")
    print("  * The firmware is running an HTTP config UI and disables AT entirely.")
    print("  * Baud is above 921600 (rare — 3000000 is used by a few Fibocom builds).")
    sys.exit(0)

print("\n=== Phase 3: run full identification on the best port ===")
for p, (baud, eol_name, eol, first) in best.items():
    print(f"[+] using {p} @ {baud} {eol_name}")
    with serial.Serial(p, baud, timeout=1.5) as s:
        for q in ("ATE1","ATI","AT+CGMI","AT+CGMM","AT+CGMR","AT+CGSN",
                  "AT+CPIN?","AT+CFUN?","AT+CIMI",
                  "AT+CUSBPIDSWITCH=?", "AT+GTUSBMODE=?", 'AT+QCFG="usbnet"',
                  "AT^SETPORT?", "AT^SYSCFG?", "AT!UDUSBCOMP?"):
            s.reset_input_buffer(); s.write((q+eol.decode()).encode()); s.flush()
            time.sleep(0.9)
            r = s.read(8192).decode(errors="replace").strip()
            print(f"  >> {q}")
            for line in r.splitlines():
                print(f"      {line}")
            print()
PY

echo
echo "[✓] deep probe done"
