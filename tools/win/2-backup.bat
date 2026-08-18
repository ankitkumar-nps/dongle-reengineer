@echo off
REM ===== FULL partition backup (restore image). Read-only, safe. =====
REM Loader is auto-selected by edl (device is UNFUSED, any 8916 loader works).
setlocal
call "%~dp0_env.bat"

for /f %%D in ('powershell -NoProfile -Command "Get-Date -Format yyyyMMdd-HHmmss"') do set "STAMP=%%D"
set "OUT=%REPO_DIR%\backups\full-%STAMP%"
mkdir "%OUT%" 2>nul

echo.
echo === Full backup -> %OUT% ===
echo (this reads every partition + writes rawprogram XML for restore; takes a few min)
python "%EDL_DIR%\edl.py" rl "%OUT%" --memory=emmc --genxml
set "RC=%ERRORLEVEL%"
echo.
echo edl exit=%RC%

echo === sha256 of dumped partitions ===
powershell -NoProfile -Command "Get-ChildItem '%OUT%\*.bin' | Get-FileHash -Algorithm SHA256 | Select-Object Hash,@{n='File';e={Split-Path $_.Path -Leaf}} | Format-Table -Auto | Out-File -Encoding utf8 '%OUT%\SHA256SUMS.txt'; Get-Content '%OUT%\SHA256SUMS.txt'"

echo.
echo Backup + checksums written to: %OUT%
echo If edl exit is not 0 or partitions are missing, the loader may have wedged:
echo   unplug/replug the dongle, run 1-enter-edl.bat, then re-run this.
endlocal
