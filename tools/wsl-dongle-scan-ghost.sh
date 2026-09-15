#!/bin/bash
H=192.168.5.1
SSH="sshpass -p openstick123 ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=8"
$SSH user@$H "echo 1 | sudo -S -p '' bash -c '
IW=/usr/sbin/iw
echo ---LINK_STATE---
\$IW dev wlan0 link
echo ---NM_STATE---
nmcli -t -f DEVICE,STATE,CONNECTION device status | grep wlan0
echo ---SCAN_for_ghost_and_neighbours---
\$IW dev wlan0 scan 2>/dev/null | grep -iE \"^BSS|signal:|SSID:\" | grep -iA2 -E \"ghost|SSID: ghost\"
echo ---ghost_signal_only---
\$IW dev wlan0 scan 2>/dev/null | awk \"/signal:/{sig=\\\$2} /SSID: ghost\$/{print \\\"ghost \\\" sig \\\" dBm\\\"}\"
echo ---total_APs_visible_here---
nmcli -t -f SSID device wifi list --rescan yes 2>/dev/null | grep -c .
'"
echo "EXIT=$?"
