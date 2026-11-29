@echo off
setlocal
title Omarchy on Windows - Installer
echo Starting Omarchy on Windows automated installer...
echo.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1" %*
echo.
pause
