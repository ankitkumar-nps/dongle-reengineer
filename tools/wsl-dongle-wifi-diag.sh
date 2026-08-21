#!/bin/bash
H=192.168.5.1
SSH="sshpass -p openstick123 ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=8"
REMOTE='
echo "=== reachable, uptime ==="; uptime
echo "=== does dongle have internet? ==="; timeout 5 ping -c1 -W3 1.1.1.1 >/dev/null 2>&1 && echo NET_OK || echo NO_NET
echo "=== remoteproc (pronto/wcnss) ==="
for r in /sys/class/remoteproc/*; do [ -e "$r/name" ] && echo "$(basename $r): name=$(cat $r/name) state=$(cat $r/state)"; done
echo "=== firmware dirs ==="
echo "-- /lib/firmware/qcom/msm8916 --"; ls -1 /lib/firmware/qcom/msm8916/ 2>/dev/null | head -40 || echo MISSING
echo "-- /lib/firmware/qcom (wcnss*) --"; ls -1 /lib/firmware/qcom/ 2>/dev/null | grep -iE "wcnss|pronto" || echo none
echo "-- /lib/firmware/wlan/prima --"; ls -1 /lib/firmware/wlan/prima/ 2>/dev/null || echo MISSING
echo "-- find any WCNSS_qcom_wlan_nv / wcnss.* on rootfs --"; find /lib/firmware -iname "*wlan_nv*" -o -iname "wcnss.*" 2>/dev/null | head
echo "=== wcn36xx / pronto / wcnss dmesg (from boot) ==="
echo 1 | sudo -S -p "" dmesg 2>/dev/null | grep -iE "wcn36xx|wcnss|pronto|remoteproc.*(pronto|wlan)|failed to load|Direct firmware load" | head -40
echo "=== rfkill / iw / nmcli ==="
rfkill list 2>/dev/null
iw dev 2>/dev/null
nmcli -t device status 2>/dev/null | grep -i wifi
echo "=== dtb in use ==="; grep -i fdt /boot/extlinux/extlinux.conf
echo "=== dtbs available (all msm8916) ==="; ls -1 /boot/dtbs/qcom/ 2>/dev/null | grep msm8916 || ls -1 /dtbs/qcom/ 2>/dev/null | grep msm8916
'
timeout 40 $SSH user@$H "$REMOTE" 2>&1
echo "SSH_EXIT=$?"
