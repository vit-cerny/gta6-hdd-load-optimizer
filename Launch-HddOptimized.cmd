@echo off
setlocal
if "%~3"=="" (
  echo Usage: Launch-HddOptimized.cmd "GameRoot" "CacheRoot" "LauncherPath" [VisualSafe^|Subtle^|Balanced^|HddMax]
  echo Example: Launch-HddOptimized.cmd "E:\Games\GTA VI\Game" "D:\GTA6-HotCache" "E:\VODKA\vodka-launcher.exe" VisualSafe
  pause
  exit /b 2
)
set "PROFILE=%~4"
if "%PROFILE%"=="" set "PROFILE=VisualSafe"
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0Launch-HddOptimized.ps1" -GameRoot "%~1" -CacheRoot "%~2" -LauncherPath "%~3" -Profile "%PROFILE%"
if errorlevel 1 (
  echo.
  echo Optimizer could not finish. The launcher was not started.
  pause
  exit /b 1
)
