#!/usr/bin/env bash
# probe_uart.sh — walk-through helper for identifying UART pads with a multimeter.
# Records what you find into notes/pcb-<date>.md. No hardware writes.
set -euo pipefail

NOTES_DIR="$(dirname "$0")/../notes"
mkdir -p "$NOTES_DIR"
OUT="$NOTES_DIR/pcb-$(date +%Y%m%d-%H%M%S).md"

ask() {
  local q="$1"
  read -r -p "$q " ANS
  printf -- '- **%s** %s\n' "$q" "$ANS" >> "$OUT"
}

{
  echo "# PCB probe session — $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo
  echo "Operator: $(whoami)@$(hostname)"
  echo
} > "$OUT"

cat <<'EOF'
============================================================
 UART PAD DISCOVERY — multimeter procedure
============================================================
This script asks questions and records your answers.
Do not skip the safety steps.

STEP 0. Disconnect the device from USB / power.
STEP 1. Photograph both sides of the PCB; save under notes/.
        Enter the filenames you saved when prompted.
STEP 2. Identify candidate pads: a row of 3-4 unpopulated
        pads or vias near the SoC, often TP1..4, J1, DBG, UART.
STEP 3. Switch multimeter to CONTINUITY. Probe each candidate
        against a known ground (USB shell, shield can).
STEP 4. Only one that beeps continuously = GND.
STEP 5. Re-connect power. Switch DMM to DC VOLTS (20V).
STEP 6. Probe remaining pads vs GND during boot.
STEP 7. Classify:
        - Steady 1.8V/3.3V, no dips     => VCC   (SKIP; do not wire)
        - Idle high with dips over 10s  => TX    (device transmits)
        - Idle high, dead flat          => RX    (device listens)
============================================================
EOF

ask "Photo file front:"
ask "Photo file back:"
ask "SoC top-marking (exact text, e.g. MSM8916 / MT7688 / S905W):"
ask "eMMC / flash chip marking:"
ask "PMIC chip marking (if visible):"
ask "Candidate pad group location (near which chip):"
ask "Number of candidate pads (usually 3 or 4):"
ask "Pad you identified as GND (label + physical position):"
ask "Pad you identified as VCC (label + measured volts):"
ask "Pad you identified as TX (idle voltage + observed dips y/n):"
ask "Pad you identified as RX (idle voltage):"
ask "Suspected logic level (1.8V or 3.3V):"
ask "Recommended baud to try first (default 115200):"

cat >> "$OUT" <<EOF

## Wiring plan
- Adapter GND  ↔ device GND  (connect first, before power)
- Adapter RX   ↔ device TX
- Adapter TX   ↔ device RX
- Adapter VCC  → **not connected** (device has its own power)

## Next command
\`\`\`
python3 scripts/listen_serial.py \\
  --port /dev/ttyUSB0 --autobaud \\
  --log logs/first-boot.log
\`\`\`
EOF

echo
echo "Session written to: $OUT"
