@echo off
REM ===== Shared environment for all dongle EDL helpers =====
REM MSM8916 UZ801/UFI003 dongle, VID 05C6 PID 9091(adb) / 9008(EDL)

REM --- edit these two if the tree moves ---
set "EDL_DIR=C:\Users\NowPurchase\dongle-reengineer\tools\edl"
set "REPO_DIR=C:\Users\NowPurchase\dongle-reengineer"

REM CRITICAL: edl's progress bar prints U+2588 block chars. Without UTF-8 the
REM Windows console/redirect defaults to cp1252 and the dump CRASHES mid-read
REM (UnicodeEncodeError). This one line is what fixed our backup.
set "PYTHONIOENCODING=utf-8"
chcp 65001 >nul 2>&1

set "EDL=python "%EDL_DIR%\edl.py""
