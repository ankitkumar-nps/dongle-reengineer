#!/bin/bash
H=192.168.5.1
SSH="sshpass -p openstick123 ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=8"
$SSH user@$H 'echo 1 | sudo -S -p "" bash -c "
echo === firmware path / mounts ===
readlink -f /lib /lib/firmware
cat /sys/module/firmware_class/parameters/path 2>/dev/null
mount | grep -E \" /lib| /usr| firmware| overlay\" | head
echo === is regdb actually there now? ===
ls -lL /lib/firmware/regulatory.db* 2>&1
ls -lL /usr/lib/firmware/regulatory.db* 2>&1
echo === kernel signed-regdb requirement ===
zcat /proc/config.gz 2>/dev/null | grep -i REGDB || echo no-configgz
echo === try loading regdb via manual request + reg set ===
iw reg set IN 2>&1
sleep 1
iw reg get 2>&1 | head -5
echo === nmcli wifi list ===
nmcli device wifi rescan 2>&1; sleep 3; nmcli -f SSID,CHAN,SIGNAL device wifi list 2>&1 | head -8
echo === direct hostapd AP test on wlan0 ===
ip link set wlan0 up 2>&1
cat > /tmp/ap.conf <<EOF
interface=wlan0
driver=nl80211
ssid=DongleForge
hw_mode=g
channel=6
auth_algs=1
wpa=2
wpa_passphrase=dongle12345
wpa_key_mgmt=WPA-PSK
rsn_pairwise=CCMP
country_code=IN
EOF
timeout 12 hostapd -t /tmp/ap.conf 2>&1 | tail -25
"'
echo "EXIT=$?"
