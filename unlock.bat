@echo off
setlocal
powershell.exe -NoProfile -File "%~dp0scripts\unlock-i2217.ps1" %*
set "result=%errorlevel%"
echo.
if not "%result%"=="0" echo Stopped. Read the error above before doing anything else.
pause
exit /b %result%
