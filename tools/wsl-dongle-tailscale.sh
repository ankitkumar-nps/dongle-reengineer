#!/bin/bash
# Install Tailscale on the dongle (over WiFi) and start interactive login.
H=192.168.2.213
SSH="sshpass -p openstick123 ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=10"

echo "=== ensure curl, then install tailscale ==="
$SSH user@$H 'echo 1 | sudo -S -p "" bash -c "
command -v curl >/dev/null || { apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq curl ca-certificates; }
command -v tailscale >/dev/null && { echo already-installed; tailscale version; } || {
  curl -fsSL https://tailscale.com/install.sh | sh 2>&1 | tail -10
}
systemctl enable --now tailscaled 2>&1
echo -n \"tailscaled: \"; systemctl is-active tailscaled
tailscale version 2>&1 | head -1
"'
echo "=== tailscale up (login URL; returns after timeout) ==="
$SSH user@$H 'echo 1 | sudo -S -p "" tailscale up --hostname dongle-openstick --accept-dns=false --timeout 25s 2>&1' || true
echo "EXIT=$?"
