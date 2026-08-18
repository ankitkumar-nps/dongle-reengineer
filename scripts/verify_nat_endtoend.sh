#!/usr/bin/env bash
# verify_nat_endtoend.sh — prove the FORWARD+MASQUERADE path works by simulating
# a gadget in a network namespace and having it POST to webhook.site.
#
# We can't cleanly source-bind curl on the host to test this (locally-generated
# traffic doesn't traverse FORWARD). A netns is the smallest real "other host".
set -euo pipefail

UUID="${1:-c25d9237-3d42-4aee-9fc0-d16c68442d49}"
POST_URL="https://webhook.site/${UUID}"
NS=gadget-sim
V_HOST=gveth-h
V_NS=gveth-g

[[ $EUID -eq 0 ]] || { echo "run with sudo"; exit 1; }

cleanup() {
  ip netns del "$NS" 2>/dev/null || true
  ip link del "$V_HOST" 2>/dev/null || true
  iptables -D FORWARD -i "$V_HOST" -o wlp0s20f3 -j ACCEPT 2>/dev/null || true
  iptables -D FORWARD -i wlp0s20f3 -o "$V_HOST" -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT 2>/dev/null || true
}
trap cleanup EXIT

echo "[+] building fake gadget in netns"
ip netns add "$NS"
ip link add "$V_HOST" type veth peer name "$V_NS"
ip link set "$V_NS" netns "$NS"
ip addr add 192.168.99.1/24 dev "$V_HOST"
ip link set "$V_HOST" up
ip -n "$NS" addr add 192.168.99.2/24 dev "$V_NS"
ip -n "$NS" link set "$V_NS" up
ip -n "$NS" link set lo up
ip -n "$NS" route add default via 192.168.99.1

# resolv.conf for the netns
mkdir -p /etc/netns/"$NS"
echo 'nameserver 1.1.1.1' > /etc/netns/"$NS"/resolv.conf

# hook the veth into FORWARD (reuse the existing MASQUERADE on wlp0s20f3)
iptables -I FORWARD 1 -i "$V_HOST" -o wlp0s20f3 -j ACCEPT
iptables -I FORWARD 1 -i wlp0s20f3 -o "$V_HOST" -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT

echo "[+] POST from inside the netns (goes: netns → veth → FORWARD → MASQUERADE → wlp0s20f3 → internet)"
ip netns exec "$NS" curl -sS -m 15 \
  -w '\nHTTP:%{http_code} TIME:%{time_total}s\n' \
  -H 'Content-Type: application/json' \
  -H 'X-Sent-From: netns-simulated-gadget' \
  -d "{\"src\":\"netns-sim\",\"note\":\"proves FORWARD+MASQUERADE path\",\"ts\":\"$(date -u +%FT%TZ)\"}" \
  "$POST_URL"

echo
echo "[+] check the inspection page:"
echo "    https://webhook.site/#!/${UUID}"
echo
echo "[+] pull the last 3 requests via API to confirm arrival:"
curl -sS "https://webhook.site/token/${UUID}/requests?page=1&sorting=newest&per_page=3" \
  | python3 -c 'import sys,json; d=json.load(sys.stdin); [print(r["created_at"], r["method"], r.get("headers",{}).get("x-sent-from",["-"])[0], "→", r.get("ip")) for r in d.get("data",[])]'
