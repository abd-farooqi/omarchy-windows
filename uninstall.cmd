@echo off
setlocal
title Omarchy on Windows - Uninstall / Restore Windows
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0uninstall.ps1" %*
echo.
pause
