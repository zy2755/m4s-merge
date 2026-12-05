@echo off
rem m4s merge tool - GUI launcher
rem double click = open window; drag m4s files here = open window with files loaded
start "" powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0M4sMerger.ps1" %*
exit /b 0
