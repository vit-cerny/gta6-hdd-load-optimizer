@echo off
setlocal
if "%~3"=="" (
  echo Usage: Launch-HddOptimized.cmd "GameRoot" "CacheRoot" "LauncherPath" [VisualSafe^|Subtle^|Balanced^|HddMax] [Ssd^|Hdd] [MoveOptiSIXCache]
  echo Example SSD cache: Launch-HddOptimized.cmd "E:\Games\GTA VI\Game" "D:\GTA6-HotCache" "E:\VODKA\vodka-launcher.exe" VisualSafe Ssd
  echo Example HDD only:  Launch-HddOptimized.cmd "E:\Games\GTA VI\Game" "D:\GTA6-HotCache" "E:\VODKA\vodka-launcher.exe" VisualSafe Hdd
  echo Example with OptiSIX on SSD: Launch-HddOptimized.cmd "E:\Games\GTA VI\Game" "D:\GTA6-HotCache" "E:\VODKA\vodka-launcher.exe" VisualSafe Ssd MoveOptiSIXCache
  pause
  exit /b 2
)
set "PROFILE=%~4"
set "CACHE_MODE=Ssd"
set "MOVE_CACHE="
if /I "%~4"=="MoveOptiSIXCache" (
  set "PROFILE=VisualSafe"
  set "MOVE_CACHE=-MoveOptiSIXCache"
)
if /I "%~4"=="Hdd" (
  set "PROFILE=VisualSafe"
  set "CACHE_MODE=Hdd"
)
if /I "%~4"=="Ssd" set "PROFILE=VisualSafe"
if "%PROFILE%"=="" set "PROFILE=VisualSafe"
if /I "%~5"=="Hdd" set "CACHE_MODE=Hdd"
if /I "%~5"=="Ssd" set "CACHE_MODE=Ssd"
if /I "%~5"=="MoveOptiSIXCache" set "MOVE_CACHE=-MoveOptiSIXCache"
if /I "%~6"=="Hdd" set "CACHE_MODE=Hdd"
if /I "%~6"=="Ssd" set "CACHE_MODE=Ssd"
if /I "%~6"=="MoveOptiSIXCache" set "MOVE_CACHE=-MoveOptiSIXCache"
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0Launch-HddOptimized.ps1" -GameRoot "%~1" -CacheRoot "%~2" -LauncherPath "%~3" -Profile "%PROFILE%" -HotCacheMode "%CACHE_MODE%" %MOVE_CACHE%
if errorlevel 1 (
  echo.
  echo Optimizer could not finish. The launcher was not started.
  pause
  exit /b 1
)
