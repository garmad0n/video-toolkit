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
echo Updating installed Video Toolkit...
echo.
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0update.ps1" %*
echo.
pause
endlocal
