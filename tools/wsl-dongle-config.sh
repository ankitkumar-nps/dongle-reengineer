#!/bin/bash
# Configure OpenStick: known password, password-SSH, WiFi AP attempt.
# All root ops run in ONE `sudo -S bash -c` so the sudo password (fed once on
# stdin) doesn't collide with chpasswd's heredoc input.
H=192.168.5.1
PW=1                       # current default password for 'user'
SSH="sshpass -p $PW ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=8"

REMOTE='echo 1 | sudo -S -p "" bash -c '\''
chpasswd <<EOF
user:openstick123
root:openstick123
EOF
echo "  passwords set -> openstick123"
sed -i "s/^#\?PasswordAuthentication.*/PasswordAuthentication yes/" /etc/ssh/sshd_config
systemctl enable ssh >/dev/null 2>&1
systemctl restart ssh
echo -n "  ssh active: "; systemctl is-active ssh
echo "=== WiFi up attempt ==="
rfkill unblock all 2>/dev/null || true
nmcli radio wifi on 2>/dev/null || true
ip link set wlan0 up 2>&1 || echo "  wlan0 up FAILED"
sleep 2
echo -n "  wlan0: "; ip -br link show wlan0 2>&1
echo "  --- wifi dmesg tail ---"
dmesg 2>/dev/null | grep -iE "wcnss|wlan|wcn36|ath10|ath6|rtl|firmware.*wlan|regulatory" | tail -6
echo "=== nmcli AP hotspot DongleForge ==="
if nmcli device wifi hotspot ifname wlan0 ssid DongleForge password dongle12345 2>&1; then
  echo "  HOTSPOT_UP"; nmcli -g IP4.ADDRESS device show wlan0 2>/dev/null
else
  echo "  HOTSPOT_FAILED"
fi
'\'''
timeout 60 $SSH user@$H "$REMOTE" 2>&1
echo "SSH_EXIT=$?"
