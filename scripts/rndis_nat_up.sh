#!/usr/bin/env bash
# rndis_nat_up.sh — bring up NAT so the RNDIS gadget can reach the internet.
#
#   RNDIS interface:  enxdeadbeef0001  (192.168.7.0/24, gadget already assigns
#                                       itself an IP in this subnet)
#   Internet uplink:  wlp0s20f3        (your WiFi)
#
# Idempotent: re-running does not stack duplicate rules.
set -euo pipefail

RNDIS_IF="${RNDIS_IF:-enxdeadbeef0001}"
WAN_IF="${WAN_IF:-wlp0s20f3}"

[[ $EUID -eq 0 ]] || { echo "run with sudo"; exit 1; }

echo "[+] verifying interfaces exist"
ip -o link show "$RNDIS_IF" >/dev/null || { echo "no $RNDIS_IF"; exit 1; }
ip -o link show "$WAN_IF"   >/dev/null || { echo "no $WAN_IF (edit WAN_IF=)"; exit 1; }

echo "[+] enabling IPv4 forwarding (runtime + persistent)"
sysctl -w net.ipv4.ip_forward=1
install -d /etc/sysctl.d
cat >/etc/sysctl.d/99-rndis-nat.conf <<'EOF'
net.ipv4.ip_forward = 1
EOF

add_rule() {  # add_rule <table> <chain> <spec>
  local table="$1" chain="$2"; shift 2
  if ! iptables -t "$table" -C "$chain" "$@" 2>/dev/null; then
    iptables -t "$table" -A "$chain" "$@"
    echo "    +${table}/${chain}: $*"
  else
    echo "    =${table}/${chain}: $* (already present)"
  fi
}

echo "[+] installing iptables rules"
add_rule nat    POSTROUTING -o "$WAN_IF"  -j MASQUERADE
add_rule filter FORWARD     -i "$RNDIS_IF" -o "$WAN_IF" -j ACCEPT
add_rule filter FORWARD     -i "$WAN_IF"   -o "$RNDIS_IF" -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT

echo "[+] persisting rules via iptables-persistent (if installed)"
if command -v netfilter-persistent >/dev/null 2>&1; then
  netfilter-persistent save
else
  install -d /etc/iptables
  iptables-save  > /etc/iptables/rules.v4
  cat >/etc/systemd/system/rndis-nat.service <<'EOF'
[Unit]
Description=Restore iptables rules for RNDIS NAT
After=network-pre.target
Before=network.target

[Service]
Type=oneshot
ExecStart=/sbin/iptables-restore /etc/iptables/rules.v4
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF
  systemctl daemon-reload
  systemctl enable rndis-nat.service >/dev/null
  echo "    installed rndis-nat.service (systemd)"
fi

echo
echo "[✓] done. verify with:"
echo "    cat /proc/sys/net/ipv4/ip_forward"
echo "    iptables -t nat -S POSTROUTING"
echo "    iptables -S FORWARD"
echo
echo "on the gadget side, make sure it has:"
echo "    default route → 192.168.7.34   (this host)"
echo "    DNS           → 1.1.1.1 or 8.8.8.8   (or run dnsmasq here)"
