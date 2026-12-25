@echo off
setlocal
title GTA VI HDD / NVMe cache monitor
if "%~1"=="" (
  powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0Monitor-HddCache.ps1"
) else (
  powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0Monitor-HddCache.ps1" -GameRoot "%~1"
)
