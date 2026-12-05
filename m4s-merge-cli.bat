@echo off
rem m4s merge tool - command line mode (black console window, shows text result)
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0m4s-merge.ps1" %*
echo.
pause
