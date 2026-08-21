#!/bin/bash
# Switch dongle DTB uz801v3 -> thwc-ufi001c (correct for UFI003 board) and reboot.
# Backs up extlinux.conf first. Recovery if it fails to boot: EDL re-flash boot / mount rootfs.
H=192.168.5.1
SSH="sshpass -p openstick123 ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=8"

$SSH user@$H 'echo 1 | sudo -S -p "" bash -c "
set -e
cd /boot/extlinux
cp -n extlinux.conf extlinux.conf.uz801-bak
echo BEFORE:; grep -i fdt extlinux.conf
sed -i s@msm8916-yiming-uz801v3.dtb@msm8916-thwc-ufi001c.dtb@ extlinux.conf
echo AFTER:; grep -i fdt extlinux.conf
test -f /dtbs/qcom/msm8916-thwc-ufi001c.dtb && echo DTB_PRESENT || echo DTB_MISSING
sync
"'
echo "SWITCH_EXIT=$?  -- rebooting now"
$SSH user@$H 'echo 1 | sudo -S -p "" systemctl reboot' 2>&1 || true
echo "REBOOT_ISSUED"
