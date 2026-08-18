@echo off
REM ===== Put the dongle into EDL (Qualcomm 9008 / Sahara) =====
setlocal
call "%~dp0_env.bat"

echo.
echo === current adb devices ===
adb devices
echo.
echo === rebooting dongle into EDL (9008) ... this ENDS adb ===
adb reboot edl
echo.
echo Waiting for the 05C6:9008 EDL device to appear (WinUSB should auto-bind)...

set /a tries=0
:wait
for /f %%S in ('powershell -NoProfile -Command "(Get-PnpDevice -PresentOnly ^| Where-Object { $_.InstanceId -match 'VID_05C6&PID_9008' } ^| Select-Object -First 1 -ExpandProperty Status)"') do set "ST=%%S"
if defined ST goto found
set /a tries+=1
if %tries% geq 30 goto timeout
powershell -NoProfile -Command "Start-Sleep -Milliseconds 700" >nul
goto wait

:found
echo.
echo EDL device present. Status=%ST%
if /I not "%ST%"=="OK" (
  echo   ^!^! Status is not OK - driver not bound. Run Zadig once:
  echo      "%EDL_DIR%\Drivers\Windows\zadig-2.8.exe"
  echo      Options ^> List All Devices ^> pick QHSUSB__BULK 05C6:9008 ^> WinUSB ^> Install
)
echo.
echo Ready. Now run 2-backup.bat (first time) or 3-printgpt.bat.
goto end

:timeout
echo.
echo TIMED OUT waiting for 9008. If the dongle rebooted back to Android instead,
echo just re-run this script. If it is stuck, unplug/replug the dongle.
:end
endlocal
