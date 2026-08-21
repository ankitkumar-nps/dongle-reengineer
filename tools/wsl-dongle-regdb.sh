#!/bin/bash
# Copy wireless-regdb (regulatory.db) from WSL to the dongle and install it.
H=192.168.5.1
SCP="sshpass -p openstick123 scp -O -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=8"
SSH="sshpass -p openstick123 ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=8"

echo "=== copy regdb to /tmp on dongle ==="
$SCP /lib/firmware/regulatory.db /lib/firmware/regulatory.db.p7s user@$H:/tmp/ && echo SCP_OK || { echo SCP_FAIL; exit 1; }

echo "=== install into /lib/firmware + reload cfg80211 ==="
$SSH user@$H 'echo 1 | sudo -S -p "" bash -c "
cp /tmp/regulatory.db /tmp/regulatory.db.p7s /lib/firmware/
ls -l /lib/firmware/regulatory.db*
# nudge cfg80211 to re-read (reload the module chain if possible)
iw reg get 2>/dev/null | head -3
"'
echo "SSH_EXIT=$?"
