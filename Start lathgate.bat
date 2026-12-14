@echo off
cd /d "%~dp0"
wmic process where "name='powershell.exe' and commandline like '%%tray-server.ps1%%'" delete >nul 2>&1
timeout /t 1 /nobreak >nul
start "" /b powershell.exe -WindowStyle Hidden -ExecutionPolicy Bypass -File "tray-server.ps1"
