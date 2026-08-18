@echo off
REM Copy the freshly-built OpenStick images out of WSL into the repo staging dir
REM so 4-flash-openstick.bat has a stable Windows path. Images are gitignored.
setlocal
call "%~dp0_env.bat"
set "IMG=%REPO_DIR%\build\out\openstick"
mkdir "%IMG%" 2>nul
echo Copying from WSL Ubuntu ~/OpenStick-Builder/files ...
copy /Y "\\wsl.localhost\Ubuntu\root\OpenStick-Builder\files\*" "%IMG%\" 2>&1
echo.
echo Staged in %IMG% :
dir /b "%IMG%"
endlocal
