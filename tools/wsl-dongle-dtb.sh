#!/bin/bash
H=192.168.5.1
SSH="sshpass -p openstick123 ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=8"
REMOTE='
echo "=== candidate UFI/thwc DTBs present ==="
ls -1 /dtbs/qcom/ 2>/dev/null | grep -iE "ufi|thwc|uz801" || echo "(none)"
echo "=== current extlinux fdt ==="
grep -i fdt /boot/extlinux/extlinux.conf
echo "=== wcn36xx firmware present? ==="
ls -l /lib/firmware/wlan/prima/ 2>/dev/null | head
'
timeout 30 $SSH user@$H "$REMOTE" 2>&1
echo "SSH_EXIT=$?"
