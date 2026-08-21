#!/bin/bash
# Wait for the dongle to come back after the DTB switch, then re-check WiFi.
H=192.168.5.1
SSH="sshpass -p openstick123 ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=5"

echo "=== waiting for dongle SSH (up to ~140s) ==="
ok=0
for i in $(seq 1 28); do
  if $SSH user@$H "true" 2>/dev/null; then ok=1; echo "UP after ~$((i*5))s"; break; fi
  sleep 5
done
if [ $ok -eq 0 ]; then echo "DID_NOT_COME_BACK (may need EDL recovery)"; exit 2; fi

$SSH user@$H 'echo "=== dtb + uptime ==="; grep -i fdt /boot/extlinux/extlinux.conf; uptime
echo 1 | sudo -S -p "" bash -c "
echo === wcn36xx dmesg ===
dmesg | grep -iE \"wcn36xx|wcnss|regulatory\" | tail -20
echo === iw reg ===
iw reg get 2>/dev/null | head -3
echo === bring wlan0 up + scan ===
rfkill unblock all 2>/dev/null
ip link set wlan0 up 2>&1 && echo WLAN_UP_OK || echo WLAN_UP_FAIL
sleep 2
ip -br link show wlan0
iw dev wlan0 scan 2>&1 | grep -E \"SSID|BSS\" | head -10 || echo SCAN_FAILED
"'
echo "RECHECK_EXIT=$?"
