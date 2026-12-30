@echo off
setlocal EnableExtensions
cd /d "%~dp0"

where powershell.exe >nul 2>&1 || (
    echo [ERROR] Windows PowerShell was not found.
    pause
    exit /b 1
)

:: Check the current token. If it is not elevated, restart this BAT through UAC.
powershell.exe -NoProfile -Command ^
  "$p = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent()); if (-not $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { exit 1 }"
if errorlevel 1 (
    powershell.exe -NoProfile -ExecutionPolicy Bypass -Command ^
      "$arguments = @($args); Start-Process -FilePath '%~f0' -ArgumentList $arguments -WorkingDirectory '%~dp0' -Verb RunAs" %*
    if errorlevel 1 (
        echo [ERROR] UAC elevation was cancelled or failed.
        pause
        exit /b 1
    )
    exit /b 0
)

powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0Generate-GPO.ps1" %*
set "exitCode=%errorlevel%"
echo.
echo Exit code: %exitCode%
if not "%exitCode%"=="0" pause
exit /b %exitCode%
