#!/bin/bash
# Non-interactive SSH into the freshly-flashed OpenStick dongle over the USB gadget.
H=192.168.5.1
SSH="sshpass -p 1 ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=8"
REMOTE='
echo "=== WHOAMI/HOST ==="; whoami; hostname
echo "=== OS ==="; grep -E "PRETTY_NAME|VERSION=" /etc/os-release
echo "=== KERNEL ==="; uname -a
echo "=== UPTIME ==="; uptime
echo "=== SSHD ==="; systemctl is-enabled ssh 2>/dev/null; systemctl is-active ssh 2>/dev/null
echo "=== WIFI ==="; ip -br addr | grep -E "wlan|ap0" || echo "(no wlan addr)"
echo "=== AP/NM ==="; systemctl is-active hostapd 2>/dev/null; systemctl is-active NetworkManager 2>/dev/null
echo "=== FDT ==="; grep -i fdt /boot/extlinux/extlinux.conf 2>/dev/null
'
timeout 30 $SSH user@$H "$REMOTE" 2>&1
echo "SSH_EXIT=$?"
