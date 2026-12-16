@echo off
setlocal
where pwsh >nul 2>nul
if errorlevel 1 (
  echo [!] PowerShell 7 ^(pwsh.exe^) is required but was not found.
  echo     Install it with:  winget install --id Microsoft.PowerShell -e
  pause
  exit /b 1
)
echo Checking GitHub Releases for a new Video Toolkit version...
echo.
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0update-from-github.ps1" %*
echo.
pause
endlocal
