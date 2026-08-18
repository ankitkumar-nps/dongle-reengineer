# soul_gateway — the dongle's whole job

Read a sensor → POST JSON to ThingsBoard → over the dongle's own uplink. No Pi.

- `soul_gateway.py` — the agent. stdlib-only for the HTTP path (no pip on a bare
  OpenStick). Modes: `synthetic` (no hardware), `uart` (needs pyserial), `modbus`
  (needs pymodbus). Store-and-forward outbox buffers readings while offline.
- `config.example.env` → `/etc/soul_gateway.env`
- `soul-gateway.service` → systemd unit (`/opt/soul_gateway/soul_gateway.py`)
- `tests/` — see below.

## Testing WITHOUT a SIM (what we can do today)

The uplink for bring-up is **WiFi**, not cellular — so everything is testable now.

### 1. Host/offline suite (no dongle, no SIM, no meter)
Spins up a mock ThingsBoard and drives the full read→POST→ingest path, plus
offline buffering and store-and-forward:
```sh
python3 gateway/tests/test_soul_gateway.py         # or: python3 -m pytest gateway/tests -v
```
Currently 5/5 pass. This is CI-able.

### 2. On-device smoke (after flashing, over usb0/WiFi — still no SIM)
```sh
# from the host, against the dongle's usb0 gadget:
ssh user@192.168.5.1 'sh -s' < gateway/tests/device_smoke.sh          # pass: 1
# to also test the REAL uplink to ThingsBoard over WiFi:
SG_URL=https://iot.iotnp.com/api/v1/<TOKEN>/telemetry \
  ssh user@192.168.5.1 'SG_URL=$SG_URL sh -s' < gateway/tests/device_smoke.sh
```
Checks: booted Debian, python3, `/dev/ttyMSM0`, default route, agent builds JSON,
and (if `SG_URL` set) a real HTTP 200 from ThingsBoard.

## Deploy on the dongle
```sh
sudo mkdir -p /opt/soul_gateway && sudo cp soul_gateway.py /opt/soul_gateway/
sudo cp config.example.env /etc/soul_gateway.env      # then edit SG_URL / SG_MODE
sudo cp soul-gateway.service /etc/systemd/system/
sudo systemctl enable --now soul-gateway
journalctl -u soul-gateway -f
```

## When a SIM is available later
Nothing in the agent changes — the SIM just gives `rmnet_data0`/ModemManager a
route, and the same POSTs go out over LTE instead of WiFi. The reachability gate
(`SG_REACH_HOST`) already handles flaky links via the outbox.
