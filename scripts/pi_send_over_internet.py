#!/usr/bin/env python3
"""
pi_send_over_internet.py — configure the Pi Zero gadget to reach the internet
via the laptop's NAT, then POST a test JSON to webhook.site to prove it.

Topology after this runs:
    Pi wlan/other        (may or may not exist; we don't touch it)
    Pi usb0  192.168.7.1  ── RNDIS ──  laptop 192.168.7.34
                                       │
                                       ▼
                                MASQUERADE via wlp0s20f3
                                       │
                                       ▼
                                    internet

Idempotent. Reads current state, applies deltas, verifies.
"""
import json
import sys
import time
import urllib.request

import os
import paramiko

PI_HOST     = os.environ.get("PI_HOST", "192.168.7.1")   # via the RNDIS link
PI_USER     = os.environ.get("PI_USER", "pi")
PI_PASS     = os.environ.get("PI_PASS")                  # export PI_PASS=... before running
LAPTOP_IP   = os.environ.get("LAPTOP_IP", "192.168.7.34")  # our RNDIS IP = Pi's next hop
WEBHOOK_UUID = os.environ.get("WEBHOOK_UUID", "")        # reserve one at webhook.site
WEBHOOK_URL = f"https://webhook.site/{WEBHOOK_UUID}" if WEBHOOK_UUID else ""

if not PI_PASS:
    raise SystemExit("set PI_PASS env var (Pi user's ssh password) before running")
if not WEBHOOK_UUID:
    raise SystemExit("set WEBHOOK_UUID env var (get one at https://webhook.site)")


def connect() -> paramiko.SSHClient:
    ssh = paramiko.SSHClient()
    ssh.set_missing_host_key_policy(paramiko.AutoAddPolicy())
    ssh.connect(PI_HOST, username=PI_USER, password=PI_PASS,
                timeout=10, allow_agent=False, look_for_keys=False)
    return ssh


def run(ssh: paramiko.SSHClient, cmd: str, sudo: bool = False, quiet: bool = False):
    if sudo:
        # -S reads password from stdin; -p '' suppresses the prompt
        cmd = f"sudo -S -p '' bash -c {shell_quote(cmd)}"
    stdin, stdout, stderr = ssh.exec_command(cmd, get_pty=False)
    if sudo:
        stdin.write(PI_PASS + "\n"); stdin.flush()
    out = stdout.read().decode(errors="replace")
    err = stderr.read().decode(errors="replace")
    code = stdout.channel.recv_exit_status()
    if not quiet:
        print(f"  $ {cmd[:120]}")
        if out.strip():
            for l in out.rstrip().splitlines(): print(f"    | {l}")
        if err.strip():
            for l in err.rstrip().splitlines(): print(f"    ! {l}")
        print(f"    exit={code}")
    return out, err, code


def shell_quote(s: str) -> str:
    return "'" + s.replace("'", "'\\''") + "'"


def section(title: str):
    print(f"\n===== {title} =====")


def main():
    print(f"connecting to pi@{PI_HOST} ...")
    ssh = connect()

    section("1. Pi baseline state")
    run(ssh, "hostname && uname -srm")
    run(ssh, "ip -o -4 addr show")
    run(ssh, "ip -o route")
    run(ssh, "cat /etc/resolv.conf 2>/dev/null || echo '(empty resolv.conf)'")

    section("2. does the Pi already reach the internet? (5s test)")
    out, _, _ = run(ssh,
        f"curl -sS -m 5 -o /dev/null -w 'HTTP:%{{http_code}} TIME:%{{time_total}}s\\n' "
        f"-H 'X-Sent-From: pi-baseline' "
        f"-H 'Content-Type: application/json' "
        f"-d '{{\"src\":\"pi\",\"phase\":\"baseline\"}}' "
        f"{WEBHOOK_URL} || true")
    baseline_ok = "HTTP:200" in out
    print(f"    baseline reachability = {'YES' if baseline_ok else 'NO'}")

    section("3. install default gateway + DNS (runtime)")
    # runtime — safe: SSH is on-subnet, not affected by default route changes
    run(ssh, f"ip route replace default via {LAPTOP_IP} dev usb0 metric 100", sudo=True)
    run(ssh, f"bash -c 'printf \"nameserver 1.1.1.1\\nnameserver 8.8.8.8\\n\" > /etc/resolv.conf'", sudo=True)

    section("4. persist in /etc/network/interfaces.d/usb0")
    persist = (
        "cat > /etc/network/interfaces.d/usb0 << 'EOF'\n"
        "allow-hotplug usb0\n"
        "iface usb0 inet static\n"
        f"  address 192.168.7.1\n"
        f"  netmask 255.255.255.0\n"
        f"  gateway {LAPTOP_IP}\n"
        f"  dns-nameservers 1.1.1.1 8.8.8.8\n"
        "EOF"
    )
    run(ssh, persist, sudo=True)
    run(ssh, "cat /etc/network/interfaces.d/usb0")
    # also drop a permanent resolvconf head so DHCP from other ifaces doesn't nuke DNS
    run(ssh, "bash -c 'mkdir -p /etc/resolvconf/resolv.conf.d && "
             "printf \"nameserver 1.1.1.1\\nnameserver 8.8.8.8\\n\" > "
             "/etc/resolvconf/resolv.conf.d/head'", sudo=True)

    section("5. verify new state")
    run(ssh, "ip -o route")
    run(ssh, "cat /etc/resolv.conf")

    section("6. POST JSON to webhook.site via the NAT'd path")
    ts = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
    body = json.dumps({"src": "pi-zero", "note": "via laptop NAT", "ts": ts})
    out, err, code = run(ssh,
        f"curl -sS -m 20 -w 'HTTP:%{{http_code}} TIME:%{{time_total}}s\\n' "
        f"-H 'Content-Type: application/json' "
        f"-H 'X-Sent-From: pi-zero-gadget' "
        f"-d {shell_quote(body)} {WEBHOOK_URL}")
    egress_ok = "HTTP:200" in out

    ssh.close()

    section("7. confirm receipt on webhook.site (via API)")
    time.sleep(1.5)  # give the write a moment
    api = f"https://webhook.site/token/{WEBHOOK_UUID}/requests?sorting=newest&per_page=5"
    with urllib.request.urlopen(api, timeout=10) as r:
        data = json.load(r).get("data", [])
    for req in data[:5]:
        tag = (req.get("headers", {}).get("x-sent-from") or ["-"])[0]
        print(f"  {req['created_at']}  {req['method']}  from ip={req.get('ip')}  tag={tag}")
        print(f"       body: {(req.get('content') or '')[:200]}")

    print("\n" + "=" * 60)
    print(f"  baseline reachability : {'✓' if baseline_ok else '✗'}")
    print(f"  post-config egress    : {'✓' if egress_ok else '✗'}")
    print(f"  inspect in browser:   https://webhook.site/#!/{WEBHOOK_UUID}")
    print("=" * 60)
    return 0 if egress_ok else 1


if __name__ == "__main__":
    sys.exit(main())
