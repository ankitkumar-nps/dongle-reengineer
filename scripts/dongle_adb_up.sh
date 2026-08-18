#!/usr/bin/env bash
# dongle_adb_up.sh — install adb, add udev rule for 05c6, try to shell into the
# dongle over ADB. If auth granted, dumps getprop and USB function support.
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "run with sudo"; exit 1; }

echo "[+] installing android-tools-adb (idempotent)"
if ! command -v adb >/dev/null; then
  DEBIAN_FRONTEND=noninteractive apt-get -y install android-tools-adb
fi
adb --version | head -1

echo "[+] udev rule for Qualcomm 05c6 so non-root can talk to adb"
cat >/etc/udev/rules.d/51-android-qualcomm.rules <<'EOF'
SUBSYSTEM=="usb", ATTR{idVendor}=="05c6", MODE="0666", GROUP="plugdev"
EOF
udevadm control --reload-rules
udevadm trigger

echo "[+] releasing qcserial's grip on the ADB interface"
# ADB inside adbd needs the interface exposed as adb, not ttyUSB. Unbind qcserial
# from iface #3 (ADB) so adbd sees it as a bulk pipe.
for tty_dev in /sys/class/tty/ttyUSB*; do
  bn=$(basename "$tty_dev")
  full=$(readlink -f "$tty_dev/device")
  iface_dir=$(dirname "$full")
  ifn=$(cat "$iface_dir/bInterfaceNumber" 2>/dev/null || echo -1)
  sub=$(cat "$iface_dir/bInterfaceSubClass" 2>/dev/null || echo "")
  proto=$(cat "$iface_dir/bInterfaceProtocol" 2>/dev/null || echo "")
  # iface 3 with subclass 42 proto 01 is ADB
  if [[ "$sub" == "42" && "$proto" == "01" ]]; then
    ifname=$(basename "$iface_dir")
    echo "    unbinding qcserial from $ifname (the ADB iface behind $bn)"
    echo "$ifname" > /sys/bus/usb/drivers/qcserial/unbind 2>/dev/null || true
  fi
done

echo "[+] starting adb server as the user"
sudo -u "$(logname 2>/dev/null || echo np-design)" adb kill-server 2>/dev/null || true
sudo -u "$(logname 2>/dev/null || echo np-design)" adb start-server
sleep 2

echo "[+] adb devices"
sudo -u "$(logname 2>/dev/null || echo np-design)" adb devices -l

echo
echo "[+] attempting adb shell getprop (may say 'unauthorized' — that's info too)"
DEV_STATUS=$(sudo -u "$(logname 2>/dev/null || echo np-design)" adb devices | awk 'NR==2 {print $2}')
echo "    device status: ${DEV_STATUS:-<none>}"

if [[ "$DEV_STATUS" == "device" ]]; then
  echo "[+] AUTHORIZED — pulling identification and USB-function support"
  U="sudo -u $(logname 2>/dev/null || echo np-design) adb shell"

  for prop in ro.build.product ro.product.model ro.product.manufacturer \
              ro.product.brand ro.product.device ro.build.version.release \
              ro.build.version.sdk ro.hardware ro.board.platform \
              ro.boot.hardware ro.baseband ro.serialno ro.build.fingerprint \
              sys.usb.config sys.usb.state sys.usb.controller \
              persist.sys.usb.config init.svc.adbd; do
    val=$($U getprop $prop 2>/dev/null | tr -d '\r')
    printf "    %-32s = %s\n" "$prop" "$val"
  done

  echo
  echo "[+] USB function candidates supported by this firmware:"
  $U 'cat /sys/class/android_usb/android0/functions 2>/dev/null' | tr -d '\r'
  $U 'ls /sys/class/android_usb/ 2>/dev/null' | tr -d '\r'
  $U 'ls /config/usb_gadget/ 2>/dev/null' | tr -d '\r'

  echo
  echo "[+] To switch to RNDIS (do NOT run yet — one more preflight below):"
  echo "     adb shell 'setprop sys.usb.config rndis,adb'    # AOSP-style"
  echo "     adb shell 'svc usb setFunctions rndis'          # newer AOSP"
  echo
  echo "[+] preflight — does svc usb exist?"
  $U 'command -v svc && svc usb' 2>&1 | tr -d '\r' | head -20

elif [[ "$DEV_STATUS" == "unauthorized" ]]; then
  echo "[!] adbd is up but our host key is not authorized."
  echo "    Options:"
  echo "     - If the dongle has any HDMI/screen output, accept the dialog there"
  echo "     - If not: the firmware may need a pre-populated ~/.android/adb_keys"
  echo "     - If it's fully headless with no screen, we can try to inject our"
  echo "       host key via DIAG (advanced; ask if you want to go there)"
else
  echo "[!] adbd did not present a device. iface #3 might not be running adbd"
  echo "    — it could be a Qualcomm QCDM DIAG channel spoofing the ADB descriptor."
fi
