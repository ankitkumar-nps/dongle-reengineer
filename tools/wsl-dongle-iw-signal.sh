#!/bin/bash
# Install iw and read precise dBm signal + bitrates (proper antenna/range metric).
H=192.168.5.1
SSH="sshpass -p openstick123 ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=8"
$SSH user@$H 'echo 1 | sudo -S -p "" bash -c "
command -v iw >/dev/null || { apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq iw; }
echo ===LINK===
iw dev wlan0 link
echo ===STATION_DUMP===
iw dev wlan0 station dump | grep -Ei \"signal|bitrate|rx bytes|tx bytes|connected time\"
echo ===dBm_SAMPLES===
for i in 1 2 3 4 5; do iw dev wlan0 link | grep -i signal; sleep 1; done
echo ===SCAN_dBm_top===
iw dev wlan0 scan 2>/dev/null | grep -E \"SSID:|signal:\" | paste - - | sort -t: -k2 -n | head -20
"'
echo "EXIT=$?"
