#!/bin/bash
# Join the dongle's wlan0 to SSID "ghost". Password passed as $1 (empty = open).
H=192.168.5.1
SSID="ghost"
PASS="${1:-}"
SSH="sshpass -p openstick123 ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=8"

$SSH user@$H "echo 1 | sudo -S -p '' bash -c '
echo === security of $SSID ===
nmcli -f SSID,SECURITY,CHAN,SIGNAL device wifi list 2>/dev/null | grep -i \"$SSID\" | head
echo === connecting ===
if [ -n \"$PASS\" ]; then
  nmcli device wifi connect \"$SSID\" password \"$PASS\" ifname wlan0 2>&1
else
  nmcli device wifi connect \"$SSID\" ifname wlan0 2>&1
fi
echo === result ===
sleep 3
nmcli -t -f GENERAL.STATE,IP4.ADDRESS device show wlan0 2>&1 | head
ip -br addr show wlan0
'"
echo "EXIT=$?"
