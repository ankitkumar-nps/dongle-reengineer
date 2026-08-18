#!/usr/bin/env python3
"""
soul_gateway — the whole job of the dongle in one file.

Read a sensor  ->  POST JSON telemetry to a ThingsBoard URL  ->  over the dongle's
own uplink (WiFi now, LTE later). No Pi. Store-and-forward when offline.

Design goals:
  * stdlib only for the default (HTTP) path  -> runs on a bare OpenStick Debian
    with no pip install. `modbus` mode needs pymodbus; `synthetic` needs nothing.
  * testable with NO SIM and NO physical meter -> `--mode synthetic` + a fake URL
    (see gateway/tests/). Everything below the read() is identical across modes.

Config: environment variables (see gateway/config.example.env) or CLI flags.
"""
import argparse, json, os, sys, time, urllib.request, urllib.error, socket
from datetime import datetime, timezone

def log(msg):
    print(f"{datetime.now(timezone.utc).isoformat(timespec='seconds')} {msg}", flush=True)

# ---------------------------------------------------------------- sensor reads
def read_synthetic(cfg, i):
    """No hardware needed. Deterministic-ish waveform so tests can assert."""
    import math
    base = 25.0 + 5.0 * math.sin(i / 10.0)
    return {"temperature": round(base, 2), "counter": i, "source": "synthetic"}

def read_uart(cfg, i):
    """Line-based ASCII sensor on the dongle UART (/dev/ttyMSM0 by default).
    Expects either JSON per line or `key=val,key=val`. Needs pyserial."""
    import serial  # noqa: import here so synthetic/http path needs no deps
    with serial.Serial(cfg["uart_dev"], cfg["uart_baud"], timeout=cfg["timeout"]) as s:
        line = s.readline().decode("ascii", "replace").strip()
    if not line:
        raise RuntimeError("no data on UART")
    if line.startswith("{"):
        return json.loads(line)
    d = {}
    for kv in line.replace(";", ",").split(","):
        if "=" in kv:
            k, v = kv.split("=", 1)
            try: d[k.strip()] = float(v)
            except ValueError: d[k.strip()] = v.strip()
    return d or {"raw": line}

def read_modbus(cfg, i):
    """Read holding/input registers over RS485 (UART + MAX485). Needs pymodbus."""
    from pymodbus.client import ModbusSerialClient
    c = ModbusSerialClient(port=cfg["uart_dev"], baudrate=cfg["uart_baud"],
                           timeout=cfg["timeout"])
    if not c.connect():
        raise RuntimeError(f"cannot open {cfg['uart_dev']}")
    try:
        rr = c.read_holding_registers(cfg["mb_addr"], count=cfg["mb_count"],
                                      slave=cfg["mb_unit"])
        if rr.isError():
            raise RuntimeError(f"modbus error: {rr}")
        return {f"reg{cfg['mb_addr']+n}": v for n, v in enumerate(rr.registers)}
    finally:
        c.close()

READERS = {"synthetic": read_synthetic, "uart": read_uart, "modbus": read_modbus}

# ---------------------------------------------------------------- uplink
def uplink_ok(cfg):
    """Reachability check (the 'pingservice' idea): can we reach the internet /
    the NP api at all? Cheap TCP connect, no payload."""
    host, port = cfg["reach_host"], cfg["reach_port"]
    try:
        with socket.create_connection((host, port), timeout=cfg["timeout"]):
            return True
    except OSError:
        return False

def post_telemetry(cfg, payload):
    """POST one JSON object to ThingsBoard. Returns HTTP status code."""
    data = json.dumps(payload).encode()
    req = urllib.request.Request(cfg["url"], data=data,
                                 headers={"Content-Type": "application/json"},
                                 method="POST")
    with urllib.request.urlopen(req, timeout=cfg["timeout"]) as r:
        return r.status

# ---------------------------------------------------------------- store & fwd
def outbox_append(cfg, payload):
    with open(cfg["outbox"], "a") as f:
        f.write(json.dumps(payload) + "\n")

def outbox_flush(cfg):
    """Try to send everything buffered while offline. Rewrites what didn't send."""
    if not os.path.exists(cfg["outbox"]):
        return 0
    with open(cfg["outbox"]) as f:
        lines = [l for l in f.read().splitlines() if l.strip()]
    sent, remain = 0, []
    for l in lines:
        try:
            post_telemetry(cfg, json.loads(l)); sent += 1
        except Exception:
            remain.append(l)
    with open(cfg["outbox"], "w") as f:
        f.write(("\n".join(remain) + "\n") if remain else "")
    if sent:
        log(f"outbox: flushed {sent}, {len(remain)} remain")
    return sent

# ---------------------------------------------------------------- one cycle
def run_once(cfg, i=0):
    """Read once, send once (or buffer). Returns (payload, status_str).
    This is the unit the tests drive."""
    reading = READERS[cfg["mode"]](cfg, i)
    payload = dict(reading)
    payload.setdefault("ts", int(time.time() * 1000))
    if cfg["dry_run"]:
        return payload, "dry-run"
    if not uplink_ok(cfg):
        outbox_append(cfg, payload)
        return payload, "buffered(offline)"
    outbox_flush(cfg)
    code = post_telemetry(cfg, payload)
    return payload, f"sent(HTTP {code})"

def loop(cfg):
    log(f"soul_gateway start mode={cfg['mode']} url={cfg['url']} interval={cfg['interval']}s")
    i = 0
    while True:
        try:
            payload, status = run_once(cfg, i)
            log(f"#{i} {status} {json.dumps(payload)}")
        except Exception as e:
            log(f"#{i} ERROR {type(e).__name__}: {e}")
        i += 1
        if cfg["once"]:
            return
        time.sleep(cfg["interval"])

# ---------------------------------------------------------------- config
def build_cfg():
    e = os.environ.get
    p = argparse.ArgumentParser(description="soul_gateway: sensor -> JSON -> ThingsBoard")
    p.add_argument("--mode", default=e("SG_MODE", "synthetic"), choices=list(READERS))
    p.add_argument("--url", default=e("SG_URL", "http://127.0.0.1:8080/telemetry"),
                   help="ThingsBoard telemetry URL, e.g. https://iot.iotnp.com/api/v1/<TOKEN>/telemetry")
    p.add_argument("--interval", type=float, default=float(e("SG_INTERVAL", "30")))
    p.add_argument("--timeout", type=float, default=float(e("SG_TIMEOUT", "10")))
    p.add_argument("--outbox", default=e("SG_OUTBOX", "/var/lib/soul_gateway/outbox.jsonl"))
    p.add_argument("--reach-host", default=e("SG_REACH_HOST", "api.nowpurchase.com"))
    p.add_argument("--reach-port", type=int, default=int(e("SG_REACH_PORT", "443")))
    p.add_argument("--uart-dev", default=e("SG_UART_DEV", "/dev/ttyMSM0"))
    p.add_argument("--uart-baud", type=int, default=int(e("SG_UART_BAUD", "9600")))
    p.add_argument("--mb-unit", type=int, default=int(e("SG_MB_UNIT", "1")))
    p.add_argument("--mb-addr", type=int, default=int(e("SG_MB_ADDR", "0")))
    p.add_argument("--mb-count", type=int, default=int(e("SG_MB_COUNT", "2")))
    p.add_argument("--once", action="store_true", default=e("SG_ONCE") == "1")
    p.add_argument("--dry-run", action="store_true", default=e("SG_DRY_RUN") == "1")
    a = p.parse_args()
    cfg = vars(a)
    # normalise hyphen/underscore keys used above
    cfg["reach_host"], cfg["reach_port"] = a.reach_host, a.reach_port
    cfg["uart_dev"], cfg["uart_baud"] = a.uart_dev, a.uart_baud
    cfg["mb_unit"], cfg["mb_addr"], cfg["mb_count"] = a.mb_unit, a.mb_addr, a.mb_count
    cfg["dry_run"] = a.dry_run
    od = os.path.dirname(cfg["outbox"])
    if od and not cfg["dry_run"]:
        try: os.makedirs(od, exist_ok=True)
        except PermissionError: cfg["outbox"] = os.path.basename(cfg["outbox"])
    return cfg

if __name__ == "__main__":
    try:
        loop(build_cfg())
    except KeyboardInterrupt:
        log("stopped")
        sys.exit(0)
