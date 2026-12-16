@echo off
setlocal
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0deploy.ps1" %*
set "EXIT_CODE=%ERRORLEVEL%"

echo %cmdcmdline% | find /i "/c" >nul
if not errorlevel 1 pause

exit /b %EXIT_CODE%
