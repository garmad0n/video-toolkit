@echo off
setlocal
where pwsh >nul 2>nul
if errorlevel 1 (
  echo [!] PowerShell 7 ^(pwsh.exe^) is required but was not found.
  echo     Install it with:  winget install --id Microsoft.PowerShell -e
  echo     or from Microsoft Store ^(search "PowerShell"^), then reopen this window.
  pause
  exit /b 1
)
echo Installing Video Toolkit native host and reveal watcher...
echo.
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0video-toolkit\extension\install.ps1"
echo.
echo Next: open chrome://extensions (or helium://extensions / edge://extensions),
echo enable Developer mode, click Load unpacked and select the folder:
echo   %~dp0video-toolkit\extension
echo.
pause
endlocal
