#!/bin/bash
# Flash OpenStick Debian to the MSM8916 dongle via WSL fastboot (usbip-attached).
# Images + backup live on the Windows side, reached through /mnt/c.
set -u
IMG="/mnt/c/Users/NowPurchase/dongle-reengineer/build/out/openstick"
BK="/mnt/c/Users/NowPurchase/dongle-reengineer/backups/full-20260818"
FB="sudo fastboot"

say(){ echo; echo "########## $* ##########"; }
flash(){ # partition file
  echo ">>> fastboot flash $1"
  $FB flash "$1" "$2" || { echo "*** FAIL flashing $1 (exit $?) ***"; exit 10; }
}

say "sanity: device present"
$FB devices || exit 1

say "1/3 OpenStick partitions"
flash partition "$IMG/gpt_both0.bin"
flash aboot     "$IMG/aboot.mbn"
flash hyp       "$IMG/hyp.mbn"
flash rpm       "$IMG/rpm.mbn"
flash sbl1      "$IMG/sbl1.mbn"
flash tz        "$IMG/tz.mbn"
flash boot      "$IMG/boot.bin"
flash rootfs    "$IMG/rootfs.bin"

say "2/3 restore radio/IMEI from backup (non-fatal on miss)"
for n in fsc fsg modem modemst1 modemst2 persist sec; do
  echo ">>> restore $n"
  $FB flash "$n" "$BK/$n.bin" || echo "  WARN: $n restore failed"
done

say "3/3 reboot"
$FB reboot || echo "  (reboot cmd returned nonzero; device may already be rebooting)"
echo "DONE_OPENSTICK_FLASH"
