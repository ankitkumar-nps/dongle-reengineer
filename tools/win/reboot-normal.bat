@echo off
REM ===== Leave EDL / reboot the dongle back to normal OS =====
REM edl reset works when firehose is healthy. If it reports "Mode detected: error"
REM the loader is wedged -> just physically unplug/replug the dongle instead.
setlocal
call "%~dp0_env.bat"
python "%EDL_DIR%\edl.py" reset
echo.
echo If that said "Mode detected: error", unplug and replug the dongle to recover.
endlocal
