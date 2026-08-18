#!/usr/bin/env python3
"""
listen_serial.py — UART logger + optional U-Boot prompt interceptor.

Reads a USB-to-UART adapter, mirrors output to stdout + a rotating log file,
and (when --interrupt-uboot is set) hammers common autoboot-abort keys during
the first N seconds of the session so we can catch the U-Boot prompt.

Usage:
  ./listen_serial.py --port /dev/ttyUSB0 --baud 115200 --log logs/boot.log
  ./listen_serial.py --port /dev/ttyUSB0 --autobaud
  ./listen_serial.py --port /dev/ttyUSB0 --interrupt-uboot --interrupt-window 8

Baud autodetect scans common streaming-SoC bauds until a run of printable
characters appears within a short window.
"""
from __future__ import annotations

import argparse
import contextlib
import os
import re
import signal
import string
import sys
import threading
import time
from datetime import datetime, timezone
from pathlib import Path

try:
    import serial
except ImportError:
    sys.stderr.write(
        "pyserial not installed. Try: pip install --user pyserial\n"
        "or: sudo apt install python3-serial\n"
    )
    sys.exit(2)

COMMON_BAUDS = [115200, 921600, 1500000, 3000000, 57600, 38400, 9600]
PRINTABLE = set(bytes(string.printable, "ascii"))

# Keys we send during the interrupt window. Order matters — try cheap first.
INTERRUPT_SEQUENCES = [
    b" ",           # generic "any key"
    b"\r",          # newline
    b"\x03",        # Ctrl-C
    b"abcd",        # common vendor magic
    b"uboot\r",
    b"enter\r",
    b"debug\r",
    b"\x1b",        # ESC
]

UBOOT_PROMPT_RE = re.compile(rb"(=>|u-?boot\s*[#>]|\$\s*$|~\s*#\s*$)", re.IGNORECASE)


def ts() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%fZ")


def looks_printable(chunk: bytes, threshold: float = 0.75) -> bool:
    if not chunk:
        return False
    printable = sum(1 for b in chunk if b in PRINTABLE)
    return (printable / len(chunk)) >= threshold


def autobaud(port: str, per_baud_wait: float = 2.0) -> int:
    for baud in COMMON_BAUDS:
        try:
            with serial.Serial(port, baud, timeout=per_baud_wait) as s:
                s.reset_input_buffer()
                chunk = s.read(256)
                if looks_printable(chunk):
                    sys.stderr.write(f"[autobaud] locked {baud} baud\n")
                    return baud
        except serial.SerialException as e:
            sys.stderr.write(f"[autobaud] {baud}: {e}\n")
    raise SystemExit("autobaud failed — no printable stream at common bauds")


def interrupter(s: serial.Serial, window_s: float, stop_evt: threading.Event) -> None:
    end = time.monotonic() + window_s
    idx = 0
    while time.monotonic() < end and not stop_evt.is_set():
        seq = INTERRUPT_SEQUENCES[idx % len(INTERRUPT_SEQUENCES)]
        try:
            s.write(seq)
            s.flush()
        except serial.SerialException:
            return
        idx += 1
        time.sleep(0.05)


def open_log(path: Path):
    path.parent.mkdir(parents=True, exist_ok=True)
    return path.open("ab", buffering=0)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", required=True, help="e.g. /dev/ttyUSB0")
    ap.add_argument("--baud", type=int, default=115200)
    ap.add_argument("--autobaud", action="store_true",
                    help="scan common bauds and use the one that yields printable output")
    ap.add_argument("--log", default="",
                    help="path to append raw bytes; default logs/serial-<ts>.log")
    ap.add_argument("--interrupt-uboot", action="store_true",
                    help="hammer autoboot-abort keys at start of session")
    ap.add_argument("--interrupt-window", type=float, default=8.0,
                    help="seconds to send abort keys (default 8)")
    ap.add_argument("--send", default="",
                    help="write this literal string to the port after connecting")
    args = ap.parse_args()

    baud = autobaud(args.port) if args.autobaud else args.baud

    log_path = Path(args.log or f"logs/serial-{datetime.now().strftime('%Y%m%d-%H%M%S')}.log")
    log_fp = open_log(log_path)
    sys.stderr.write(f"[{ts()}] port={args.port} baud={baud} log={log_path}\n")

    stop_evt = threading.Event()
    def _handle_signal(*_):
        stop_evt.set()
    signal.signal(signal.SIGINT, _handle_signal)
    signal.signal(signal.SIGTERM, _handle_signal)

    with contextlib.closing(serial.Serial(args.port, baud, timeout=0.2)) as s:
        s.reset_input_buffer()
        if args.send:
            s.write(args.send.encode())
            s.flush()

        t = None
        if args.interrupt_uboot:
            t = threading.Thread(target=interrupter,
                                 args=(s, args.interrupt_window, stop_evt),
                                 daemon=True)
            t.start()
            sys.stderr.write(f"[{ts()}] u-boot interrupter armed for {args.interrupt_window}s\n")

        buf = bytearray()
        try:
            while not stop_evt.is_set():
                chunk = s.read(1024)
                if not chunk:
                    continue
                log_fp.write(chunk)
                try:
                    sys.stdout.buffer.write(chunk)
                    sys.stdout.flush()
                except BrokenPipeError:
                    break
                buf.extend(chunk)
                if len(buf) > 4096:
                    del buf[:-4096]
                if UBOOT_PROMPT_RE.search(buf):
                    sys.stderr.write(f"\n[{ts()}] *** U-Boot-like prompt detected ***\n")
                    buf.clear()
        finally:
            stop_evt.set()
            if t is not None:
                t.join(timeout=1.0)
            log_fp.close()
            sys.stderr.write(f"\n[{ts()}] closed. log: {log_path}\n")

    return 0


if __name__ == "__main__":
    sys.exit(main())
