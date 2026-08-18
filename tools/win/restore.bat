@echo off
REM ===== EMERGENCY RESTORE: write a backup dir back to the dongle =====
REM Usage:  restore.bat  "C:\...\dongle-reengineer\backups\full-YYYYMMDD-HHmmss"
REM Uses the rawprogram*.xml that 2-backup.bat generated. WRITES to eMMC.
setlocal
call "%~dp0_env.bat"

set "SRC=%~1"
if "%SRC%"=="" (
  echo Usage: restore.bat "path\to\backups\full-YYYYMMDD-HHmmss"
  echo Available backups:
  dir /b "%REPO_DIR%\backups"
  goto end
)
if not exist "%SRC%\rawprogram0.xml" (
  echo No rawprogram0.xml in "%SRC%" - cannot restore from this dir.
  goto end
)

echo.
echo *** THIS WILL WRITE TO THE DONGLE eMMC FROM: %SRC% ***
set /p OK="Type YES to proceed: "
if /I not "%OK%"=="YES" (echo aborted & goto end)

pushd "%SRC%"
python "%EDL_DIR%\edl.py" wl "%SRC%" --memory=emmc
popd
echo Restore finished (exit %ERRORLEVEL%).
:end
endlocal
