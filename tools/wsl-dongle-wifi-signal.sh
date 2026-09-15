#!/bin/bash
# Sample WiFi signal on the dongle (antenna range check). USB path (stable).
H=192.168.5.1
SSH="sshpass -p openstick123 ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=8"
$SSH user@$H 'echo 1 | sudo -S -p "" bash -c "
echo ===ACTIVE_LINK===
nmcli -f IN-USE,SSID,CHAN,RATE,SIGNAL device wifi list ifname wlan0 2>/dev/null | grep -E \"[*]|SSID\" | head
echo ===RSSI_dBm_proc_net_wireless===
head -2 /proc/net/wireless
for i in 1 2 3 4 5 6; do grep wlan0 /proc/net/wireless; sleep 1; done
echo ===SCAN_ALL===
nmcli device wifi rescan ifname wlan0 2>/dev/null; sleep 3
nmcli -f SSID,CHAN,SIGNAL device wifi list ifname wlan0 2>/dev/null | head -25
echo -n AP_COUNT=; nmcli -t -f SSID device wifi list ifname wlan0 2>/dev/null | grep -c .
"'
echo "EXIT=$?"
