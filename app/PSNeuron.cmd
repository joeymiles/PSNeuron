@echo off
rem Double-click to open PSNeuron without a console window.
start "" powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0Start-PSNeuron.ps1" %*
