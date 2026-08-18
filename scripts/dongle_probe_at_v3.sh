#!/usr/bin/env bash
# dongle_probe_at_v3.sh — raw fd I/O (bypasses pyserial's termios quirks),
# maps each /dev/ttyUSB* to its USB bInterfaceNumber, prefers iface #1 (the
# CDC-ACM AT channel we saw in the descriptor). Read-only.
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "run with sudo"; exit 1; }

# Re-expose ports (idempotent)
systemctl stop ModemManager 2>/dev/null || true
for d in /sys/bus/usb/drivers/qmi_wwan/*; do
  [[ -e "$d/idVendor" ]] || continue
  [[ "$(cat "$d/idVendor" 2>/dev/null)" == "05c6" ]] || continue
  echo "$(basename "$d")" > /sys/bus/usb/drivers/qmi_wwan/unbind 2>/dev/null || true
done
modprobe qcserial 2>/dev/null || true
echo "05c6 9091" > /sys/bus/usb-serial/drivers/qcserial/new_id 2>/dev/null || true
sleep 1

echo "=== tty ↔ USB interface mapping ==="
for tty in /dev/ttyUSB*; do
  bn=$(basename "$tty")
  iface_path=$(readlink -f /sys/class/tty/$bn/device 2>/dev/null)
  if [[ -n "$iface_path" && -f "$iface_path/bInterfaceNumber" ]]; then
    ifnum=$(cat "$iface_path/bInterfaceNumber")
    subclass=$(cat "$iface_path/bInterfaceSubClass" 2>/dev/null)
    proto=$(cat "$iface_path/bInterfaceProtocol" 2>/dev/null)
    echo "  $tty  →  iface #$ifnum  (subclass=$subclass proto=$proto)"
  else
    echo "  $tty  →  (no iface info)"
  fi
done
echo

python3 - <<'PY'
import os, select, sys, termios, time, glob, fcntl

def find_iface(tty):
    bn = os.path.basename(tty)
    try:
        p = os.path.realpath(f"/sys/class/tty/{bn}/device")
        with open(f"{p}/bInterfaceNumber") as f:
            return int(f.read().strip())
    except Exception:
        return None

def raw_open(port):
    fd = os.open(port, os.O_RDWR | os.O_NOCTTY | os.O_NONBLOCK)
    # Best-effort raw termios; if it fails, we still have a working fd.
    try:
        attrs = termios.tcgetattr(fd)
        # attrs = [iflag, oflag, cflag, lflag, ispeed, ospeed, cc]
        attrs[0] &= ~(termios.IGNBRK | termios.BRKINT | termios.PARMRK | termios.ISTRIP
                      | termios.INLCR | termios.IGNCR | termios.ICRNL | termios.IXON)
        attrs[1] &= ~termios.OPOST
        attrs[3] &= ~(termios.ECHO | termios.ECHONL | termios.ICANON | termios.ISIG | termios.IEXTEN)
        attrs[2] &= ~(termios.CSIZE | termios.PARENB)
        attrs[2] |= termios.CS8 | termios.CREAD | termios.CLOCAL
        # Baud — some qcserial ifaces reject; wrap in try
        try:
            attrs[4] = termios.B115200
            attrs[5] = termios.B115200
        except Exception:
            pass
        try:
            termios.tcsetattr(fd, termios.TCSANOW, attrs)
        except OSError as e:
            print(f"    (tcsetattr EINVAL on {port} — proceeding anyway: {e})")
    except Exception as e:
        print(f"    (tcgetattr failed on {port} — proceeding: {e})")
    return fd

def send_recv(fd, cmd, wait=1.2):
    # drain any pending
    try:
        while True:
            r,_,_ = select.select([fd],[],[],0)
            if not r: break
            os.read(fd, 4096)
    except Exception:
        pass
    payload = (cmd + "\r").encode()
    try:
        os.write(fd, payload)
    except OSError as e:
        return b"", f"write: {e}"
    time.sleep(wait)
    out = b""
    end = time.time() + wait + 0.5
    while time.time() < end:
        r,_,_ = select.select([fd],[],[],0.15)
        if not r: continue
        try:
            chunk = os.read(fd, 4096)
        except BlockingIOError:
            continue
        except OSError as e:
            return out, f"read: {e}"
        if not chunk: break
        out += chunk
    return out, None

ports = sorted(glob.glob("/dev/ttyUSB*"))
# Try iface #1 first (that's the CDC-ACM/AT one on this device), then others
ranked = sorted(ports, key=lambda p: (find_iface(p) != 1, find_iface(p) or 99))
print(f"probe order (best guess first): {ranked}\n")

QUERIES = [
    "AT",
    "ATE1",
    "ATI",
    "AT+CGMI", "AT+CGMM", "AT+CGMR", "AT+CGSN",
    "AT+CPIN?", "AT+CFUN?",
    "AT+CUSBPIDSWITCH=?",
    "AT+GTUSBMODE=?",
    'AT+QCFG="usbnet"',
    "AT^SETPORT?", "AT^SYSCFG?",
    "AT!UDUSBCOMP?",
]

any_answer = False
for p in ranked:
    ifn = find_iface(p)
    print(f"===== {p}  (iface #{ifn}) =====")
    try:
        fd = raw_open(p)
    except Exception as e:
        print(f"  open failed: {e}\n")
        continue

    # 1. Autobaud-train with three quick ATs
    for _ in range(3):
        try: os.write(fd, b"AT\r")
        except OSError: break
        time.sleep(0.08)
    time.sleep(0.4)
    # drain
    try:
        while True:
            r,_,_ = select.select([fd],[],[],0)
            if not r: break
            os.read(fd, 4096)
    except Exception:
        pass

    port_answered = False
    for q in QUERIES:
        data, err = send_recv(fd, q, wait=0.9)
        printable = data.decode(errors="replace").replace("\r","\\r").replace("\n","\\n")
        marker = "OK" if b"OK" in data else ("TXT" if any(c > 32 and c < 127 for c in data) else "--")
        print(f"  >> {q:<28s} [{marker}]  {printable[:200]}")
        if err:
            print(f"     ERR: {err}")
        if b"OK" in data or (data and marker == "TXT"):
            port_answered = True; any_answer = True

    os.close(fd)
    if port_answered:
        print(f"  ← this port responded to something\n")
    else:
        print()

if not any_answer:
    print("Still no response from any port.")
    print("Trying passive listen mode on each (2s each) to catch spontaneous chatter...")
    for p in ranked:
        try:
            fd = raw_open(p)
            time.sleep(2.0)
            r,_,_ = select.select([fd],[],[],0)
            if r:
                data = os.read(fd, 4096)
                print(f"  {p}: {data[:200]!r}")
            else:
                print(f"  {p}: silent")
            os.close(fd)
        except Exception as e:
            print(f"  {p}: {e}")
PY

echo
echo "[✓] v3 probe done"
