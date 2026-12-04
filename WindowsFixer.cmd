@echo off
rem WindowsFixer launcher - asks for administrator rights, then opens the window.
rem Execution policy is bypassed for this one process only; no system setting is changed.
start "" powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0WindowsFixer.ps1" %*
