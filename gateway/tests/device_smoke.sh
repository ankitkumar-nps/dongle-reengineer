#!/bin/sh
# On-device smoke test for a freshly-flashed OpenStick dongle. NO SIM NEEDED:
# everything here works over the dongle's WiFi and the usb0 gadget.
#
# Run ON the dongle (ssh user@192.168.5.1, pass 1) OR from the host via:
#   ssh user@192.168.5.1 'sh -s' < gateway/tests/device_smoke.sh
#
# Set SG_URL to your ThingsBoard telemetry URL to test the real uplink; otherwise
# the uplink test is skipped and only local checks run.
: "${SG_URL:=}"
pass=0; fail=0
ok(){ echo "PASS $1"; pass=$((pass+1)); }
no(){ echo "FAIL $1"; fail=$((fail+1)); }

echo "== soul_gateway device smoke =="

# 1) booted OpenStick Debian (not stock Android)
grep -qi debian /etc/os-release && ok "os=Debian (OpenStick)" || no "os is not Debian"

# 2) python3 present (HTTP path needs no pip)
command -v python3 >/dev/null && ok "python3 present ($(python3 -V 2>&1))" || no "no python3"

# 3) the serial-in node exists (RS485 read path; full read needs MAX485 hardware)
[ -e /dev/ttyMSM0 ] && ok "/dev/ttyMSM0 present" || echo "SKIP ttyMSM0 (name may differ; check ls /dev/tty*)"

# 4) an uplink exists (WiFi). Default route + DNS.
ip route 2>/dev/null | grep -q default && ok "default route present" || no "no default route (WiFi down?)"

# 5) synthetic end-to-end in dry-run: proves the agent runs & builds JSON on-device
if command -v python3 >/dev/null; then
  OUT=$(SG_ONCE=1 SG_DRY_RUN=1 python3 "$(dirname "$0")/../soul_gateway.py" --mode synthetic 2>&1)
  echo "$OUT" | grep -q '"temperature"' && ok "agent produced telemetry JSON" || no "agent did not produce JSON: $OUT"
fi

# 6) real uplink to ThingsBoard (only if SG_URL set)
if [ -n "$SG_URL" ]; then
  OUT=$(SG_ONCE=1 SG_URL="$SG_URL" python3 "$(dirname "$0")/../soul_gateway.py" --mode synthetic 2>&1)
  echo "$OUT" | grep -q 'sent(HTTP 200' && ok "posted to ThingsBoard ($SG_URL)" \
     || no "ThingsBoard POST failed: $OUT"
else
  echo "SKIP real uplink (set SG_URL=https://iot.iotnp.com/api/v1/<TOKEN>/telemetry to test)"
fi

# 7) mqtt-bridge style forward (optional, if socat + bridge configured)
command -v socat >/dev/null && ok "socat present (mqtt-bridge capable)" || echo "SKIP socat not installed"

echo "== $pass passed, $fail failed =="
[ "$fail" -eq 0 ]
