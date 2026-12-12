@echo off
setlocal
call "%~dp0DiskAudit.cmd" --usb-only --check
set "EXIT_CODE=%ERRORLEVEL%"
echo.
echo DiskAudit exit code: %EXIT_CODE%
pause
exit /b %EXIT_CODE%
