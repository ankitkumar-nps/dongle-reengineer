#!/usr/bin/env bash
# backup_emmc.sh — safe multi-method partition backup.
# Refuses to run any write operations. Chooses the best available channel:
#   1. Qualcomm EDL (edl.py) if 05c6:9008 present
#   2. fastboot getvar all + fetch if fastboot available
#   3. adb + dd on rooted device
#   4. UART U-Boot 'mmc read' dump (slow, last resort)
set -euo pipefail

BACKUP_DIR="$(dirname "$0")/../backups/$(date +%Y%m%d-%H%M%S)"
mkdir -p "$BACKUP_DIR"

log() { printf '[%s] %s\n' "$(date -u +%H:%M:%S)" "$*"; }
sha() { sha256sum "$1" | tee -a "$BACKUP_DIR/CHECKSUMS.sha256"; }

log "backup destination: $BACKUP_DIR"
log "== channel probe =="
lsusb | grep -E "05c6|0e8d|1b8e" || log "no known SoC loader ID visible"

# ----------------------------------------------------------------------------
# Channel 1: Qualcomm EDL via edl.py
# ----------------------------------------------------------------------------
if lsusb | grep -q "05c6:9008"; then
  log "EDL detected. edl.py path"
  if ! command -v edl.py >/dev/null 2>&1; then
    log "edl.py not installed. Install with: pip install --user edl"
    exit 2
  fi
  PROG="${FIREHOSE_PROGRAMMER:-}"
  if [[ -z "$PROG" ]]; then
    log "set FIREHOSE_PROGRAMMER=/path/to/prog_firehose_ddr.elf (or .mbn) and re-run"
    log "programmer must match this exact SoC. edl.py ships common ones."
    exit 2
  fi
  log "dumping GPT"
  edl.py --loader "$PROG" printgpt | tee "$BACKUP_DIR/gpt.txt"
  # Read raw eMMC user area (lun 0) — safest full image, but huge.
  # Prefer per-partition to avoid disk space blowups on small hosts.
  log "reading all partitions listed in GPT"
  while read -r part; do
    [[ -n "$part" ]] || continue
    log "  $part"
    edl.py --loader "$PROG" r "$part" "$BACKUP_DIR/$part.img" || log "  (failed: $part)"
    [[ -f "$BACKUP_DIR/$part.img" ]] && sha "$BACKUP_DIR/$part.img"
  done < <(edl.py --loader "$PROG" printgpt 2>/dev/null \
             | awk '/^\s*[a-zA-Z0-9_]+\s+.*sector/{print $1}')
  log "EDL backup complete"
  exit 0
fi

# ----------------------------------------------------------------------------
# Channel 2: fastboot
# ----------------------------------------------------------------------------
if command -v fastboot >/dev/null 2>&1 && fastboot devices | grep -q .; then
  log "fastboot device present"
  fastboot getvar all 2>&1 | tee "$BACKUP_DIR/fastboot-vars.txt" | head -30 || true
  # fastboot fetch only works on new Android (>=A/B, bootloader must allow).
  parts=$(fastboot getvar all 2>&1 | awk -F: '/partition-type/ {gsub(/^[[:space:]]+|[[:space:]]+$/,"",$2); print $2}' | sort -u)
  for p in $parts; do
    [[ -n "$p" ]] || continue
    log "fetch $p"
    fastboot fetch "$p" "$BACKUP_DIR/$p.img" 2>/dev/null || log "  (fetch unsupported or denied: $p)"
    [[ -f "$BACKUP_DIR/$p.img" ]] && sha "$BACKUP_DIR/$p.img"
  done
  exit 0
fi

# ----------------------------------------------------------------------------
# Channel 3: adb + dd (device must be rooted or debuggable stock)
# ----------------------------------------------------------------------------
if command -v adb >/dev/null 2>&1 && adb devices | grep -qE "device$"; then
  log "adb device present — trying dd of /dev/block/by-name/*"
  adb shell 'ls /dev/block/by-name/' | tee "$BACKUP_DIR/blocks.txt" || true
  while read -r name; do
    [[ -n "$name" ]] || continue
    log "  dd $name"
    adb exec-out "su -c 'dd if=/dev/block/by-name/$name bs=1M' 2>/dev/null" \
      > "$BACKUP_DIR/$name.img" || log "  (dd failed: $name)"
    [[ -s "$BACKUP_DIR/$name.img" ]] && sha "$BACKUP_DIR/$name.img"
  done < "$BACKUP_DIR/blocks.txt"
  exit 0
fi

# ----------------------------------------------------------------------------
# Channel 4: U-Boot over UART (last resort — slow, needs kermit / ymodem)
# ----------------------------------------------------------------------------
cat <<'EOF'
No software channel available. To dump via UART/U-Boot:

  1. Get to a U-Boot prompt (=>).
  2. From U-Boot:
       mmc dev 0
       mmc read ${loadaddr} 0 <part_sectors>
       loady   <or>   md.b ${loadaddr} <bytes>   (ymodem or hex dump)
  3. Capture the ymodem stream from your host:
       sudo apt install lrzsz
       (in picocom/minicom: ^A^R  or send via `sx <file>` on the device side)

This is the *slowest* channel (KB/s over 115200 baud) but works when no USB
loader is exposed. Full 4-8 GB eMMC dumps take many hours — dump only the
critical partitions (boot, recovery, misc, env, u-boot) via UART; get to a
U-Boot USB gadget mode (`ums 0 mmc 0`) for the big ones.
EOF
exit 3
