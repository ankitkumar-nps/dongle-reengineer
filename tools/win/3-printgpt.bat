@echo off
REM ===== Read the partition table (proves Firehose comms). Safe. =====
setlocal
call "%~dp0_env.bat"
python "%EDL_DIR%\edl.py" printgpt --memory=emmc
endlocal
