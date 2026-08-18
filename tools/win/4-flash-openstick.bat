@echo off
REM ===== Flash OpenStick Debian onto the dongle (EDL -> fastboot) =====
REM Prereqs: dongle in EDL (run 1-enter-edl.bat first if it's in Android),
REM          images staged in %REPO_DIR%\build\out\openstick\ (stage-openstick-images.bat),
REM          fastboot on PATH (platform-tools), backup at backups\full-20260818\.
REM
REM SAFE: our radio/IMEI partitions are restored from the backup at the end.
REM RECOVERABLE: if anything goes wrong, restore.bat writes the full backup back.
setlocal
call "%~dp0_env.bat"

set "IMG=%REPO_DIR%\build\out\openstick"
set "BK=%REPO_DIR%\backups\full-20260818"

if not exist "%IMG%\rootfs.bin" (
  echo Images not found in "%IMG%".
  echo Run stage-openstick-images.bat first ^(copies files\ out of WSL^).
  goto end
)

echo === Step 1/4: write aboot via EDL ===
python "%EDL_DIR%\edl.py" w aboot "%IMG%\aboot.mbn" || goto fail
echo === Step 2/4: reset into lk2nd fastboot ===
python "%EDL_DIR%\edl.py" e boot
python "%EDL_DIR%\edl.py" reset
echo.
echo The dongle is rebooting into fastboot. Windows will see a new "Android"/fastboot
echo device. If "fastboot devices" below is EMPTY, bind it with Zadig ONCE:
echo    "%EDL_DIR%\Drivers\Windows\zadig-2.8.exe"  (Options^>List All Devices^>pick the
echo    fastboot/Android device ^> WinUSB ^> Install), then press any key to retry.
pause
:fbcheck
fastboot devices
fastboot devices | findstr /r /c:"." >nul || (echo no fastboot device yet... & pause & goto fbcheck)

echo === Step 3/4: flash OpenStick partitions ===
fastboot flash partition "%IMG%\gpt_both0.bin" || goto fail
fastboot flash aboot  "%IMG%\aboot.mbn" || goto fail
fastboot flash hyp    "%IMG%\hyp.mbn"   || goto fail
fastboot flash rpm    "%IMG%\rpm.mbn"   || goto fail
fastboot flash sbl1   "%IMG%\sbl1.mbn"  || goto fail
fastboot flash tz     "%IMG%\tz.mbn"    || goto fail
fastboot flash boot   "%IMG%\boot.bin"  || goto fail
fastboot flash rootfs "%IMG%\rootfs.bin" || goto fail

echo === Step 4/4: restore radio/IMEI from our backup ===
for %%P in (fsc fsg modem modemst1 modemst2 persist sec) do (
  fastboot flash %%P "%BK%\%%P.bin" || echo   WARN: %%P restore failed
)

echo === Rebooting ===
fastboot reboot
echo.
echo Done. Dongle should boot OpenStick in ~30s.
echo   WiFi AP: Openstick / openstick   (dongle 192.168.4.1)
echo   USB gadget: dongle 192.168.5.1   (ssh user@192.168.5.1  pass 1)
echo If it does NOT boot: set the device tree ^-^> ssh in and
echo   sudo sed -i 's/yiming-uz801v3/thwc-ufi001c/' /boot/extlinux/extlinux.conf ; reboot
goto end

:fail
echo.
echo *** FLASH STEP FAILED (exit %ERRORLEVEL%). Device is recoverable via EDL. ***
echo To restore stock: reboot to EDL and run  restore.bat "%BK%"
:end
endlocal
