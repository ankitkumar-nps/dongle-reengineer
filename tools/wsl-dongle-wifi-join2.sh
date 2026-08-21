#!/bin/bash
# Explicitly create a WPA-PSK profile for "ghost" and bring it up.
H=192.168.5.1
SSID="ghost"
PASS="${1:?need password}"
SSH="sshpass -p openstick123 ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=8"

$SSH user@$H "echo 1 | sudo -S -p '' bash -c '
nmcli connection delete \"$SSID\" 2>/dev/null
nmcli connection add type wifi ifname wlan0 con-name \"$SSID\" ssid \"$SSID\" 2>&1
nmcli connection modify \"$SSID\" \
  wifi-sec.key-mgmt wpa-psk \
  wifi-sec.psk \"$PASS\" \
  connection.autoconnect yes \
  connection.autoconnect-priority 100 2>&1
echo === bring up ===
nmcli connection up \"$SSID\" 2>&1
echo === result ===
sleep 4
nmcli -t -f GENERAL.STATE,IP4.ADDRESS,IP4.GATEWAY device show wlan0 2>&1 | grep -E \"STATE|IP4\"
ip -br addr show wlan0
echo === connectivity ===
nmcli networking connectivity check 2>&1
ping -c2 -W3 1.1.1.1 2>&1 | tail -3
'"
echo "EXIT=$?"
