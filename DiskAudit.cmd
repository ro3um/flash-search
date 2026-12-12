@echo off
setlocal
setlocal EnableDelayedExpansion

set "SCRIPT_ARGS="
for %%A in (%*) do (
    if /I "%%~A"=="--usb-only" (
        set "SCRIPT_ARGS=!SCRIPT_ARGS! -UsbOnly"
    ) else if /I "%%~A"=="--json" (
        set "SCRIPT_ARGS=!SCRIPT_ARGS! -Json"
    ) else if /I "%%~A"=="--check" (
        set "SCRIPT_ARGS=!SCRIPT_ARGS! -Check"
    ) else (
        set "SCRIPT_ARGS=!SCRIPT_ARGS! %%~A"
    )
)

powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0DiskAudit.ps1" !SCRIPT_ARGS!

set "EXIT_CODE=%ERRORLEVEL%"
exit /b %EXIT_CODE%
