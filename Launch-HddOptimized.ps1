[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string] $GameRoot,

    [Parameter(Mandatory)]
    [string] $CacheRoot,

    [Parameter(Mandatory)]
    [string] $LauncherPath,

    [ValidateSet('Menu', 'VisualSafe', 'Subtle', 'Balanced', 'HddMax')]
    [string] $Profile = 'VisualSafe',

    [ValidateSet('Ssd', 'Hdd')]
    [string] $HotCacheMode = 'Ssd',

    [ValidateRange(1, 8)]
    [int] $CopyThreads = 2,

    [switch] $MoveOptiSIXCache,

    [string[]] $LauncherArguments = @()
)

$ErrorActionPreference = 'Stop'
if ($HotCacheMode -eq 'Hdd' -and $MoveOptiSIXCache) {
    throw '-MoveOptiSIXCache cannot be combined with -HotCacheMode Hdd. Choose SSD hot-cache mode or HDD-only mode.'
}
if (-not [IO.Path]::IsPathRooted($CacheRoot)) {
    throw 'CacheRoot must be a full path to a local cache folder.'
}
$cacheRootPath = [IO.Path]::GetFullPath($CacheRoot).TrimEnd('\')
$gameRootPath = (Resolve-Path -LiteralPath $GameRoot).Path
if (-not (Get-Item -LiteralPath $gameRootPath).PSIsContainer) {
    throw "GameRoot is not a folder: $gameRootPath"
}
if (-not (Test-Path -LiteralPath $LauncherPath -PathType Leaf)) {
    throw "Launcher was not found: $LauncherPath"
}
$launcherPathResolved = (Resolve-Path -LiteralPath $LauncherPath).Path
if (Get-Process -Name 'vodka', 'game_scarlett_master' -ErrorAction SilentlyContinue) {
    throw 'A VODKA/game process is still running. Exit the game or shader preparation normally, then run this pre-launch setup.'
}

$manager = Join-Path $PSScriptRoot 'Manage-HddHotCache.ps1'
$qualityTool = Join-Path $PSScriptRoot 'Set-HddQualityProfile.ps1'
$optisixCacheTool = Join-Path $PSScriptRoot 'Manage-OptiSIXDiskCache.ps1'
foreach ($tool in $manager, $qualityTool, $optisixCacheTool) {
    if (-not (Test-Path -LiteralPath $tool -PathType Leaf)) {
        throw "Required helper is missing: $tool"
    }
}

$optisixCacheRoot = Join-Path $cacheRootPath 'optisix-cache'
if ($HotCacheMode -eq 'Hdd') {
    Write-Host 'Switching the terrain folder back to the HDD (the SSD copy is kept for later)...'
    & $manager -GameRoot $gameRootPath -RelativePath 'data\ttdb\terrain' -CacheRoot $cacheRootPath -CopyThreads $CopyThreads -Action Disable

    $needsOptiSIXRestore = $false
    foreach ($name in @('optisix_cache.bin', 'optisix_cache.idx', 'optisix_disk.txt')) {
        $livePath = Join-Path $gameRootPath $name
        $liveItem = Get-Item -LiteralPath $livePath -Force -ErrorAction SilentlyContinue
        if ($liveItem -and (($liveItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0)) {
            $needsOptiSIXRestore = $true
        } elseif (-not $liveItem -and (Test-Path -LiteralPath "$livePath.hdd-original" -PathType Leaf)) {
            $needsOptiSIXRestore = $true
        }
    }
    if ($needsOptiSIXRestore) {
        $plan = & $optisixCacheTool -GameRoot $gameRootPath -CacheRoot $optisixCacheRoot -Action Restore -PlanOnly
        if ($plan.NeedsElevation) {
            $arguments = '-NoLogo -NoProfile -ExecutionPolicy Bypass -File "{0}" -GameRoot "{1}" -CacheRoot "{2}" -Action Restore' -f
                $optisixCacheTool, $gameRootPath, $optisixCacheRoot
            Write-Host 'Restoring OptiSIX cache files to their retained HDD copies. Windows will ask for one-time administrator approval; SSD copies are kept.'
            $elevated = Start-Process -FilePath 'powershell.exe' -ArgumentList $arguments -Verb RunAs -Wait -PassThru
            if ($elevated.ExitCode -ne 0) {
                throw "OptiSIX cache restore failed with exit code $($elevated.ExitCode). Terrain is already back on the HDD."
            }
        } else {
            & $optisixCacheTool -GameRoot $gameRootPath -CacheRoot $optisixCacheRoot -Action Restore
        }
    } else {
        Write-Host 'OptiSIX disk cache is already using HDD files or has no relocated cache files.'
    }
} else {
    Write-Host 'Checking/enabling the selected SSD hot-folder cache...'
    & $manager -GameRoot $gameRootPath -RelativePath 'data\ttdb\terrain' -CacheRoot $cacheRootPath -CopyThreads $CopyThreads -Action Enable

    if ($MoveOptiSIXCache) {
        $plan = & $optisixCacheTool -GameRoot $gameRootPath -CacheRoot $optisixCacheRoot -Action Enable -PlanOnly
        if ($plan.NeedsElevation) {
            $arguments = '-NoLogo -NoProfile -ExecutionPolicy Bypass -File "{0}" -GameRoot "{1}" -CacheRoot "{2}" -Action Enable' -f
                $optisixCacheTool, $gameRootPath, $optisixCacheRoot
            Write-Host 'Relocating OptiSIX cache files to NVMe. Windows will ask for one-time administrator approval.'
            $elevated = Start-Process -FilePath 'powershell.exe' -ArgumentList $arguments -Verb RunAs -Wait -PassThru
            if ($elevated.ExitCode -ne 0) {
                throw "OptiSIX cache relocation failed with exit code $($elevated.ExitCode). HDD originals were retained."
            }
        } else {
            Write-Host 'OptiSIX cache is already on the configured SSD path.'
        }
    }
}

Write-Host "Applying the $Profile pre-launch profile..."
& $qualityTool -GameRoot $gameRootPath -Profile $Profile

$launcherName = [IO.Path]::GetFileNameWithoutExtension($launcherPathResolved)
if (Get-Process -Name $launcherName -ErrorAction SilentlyContinue) {
    Write-Host "$launcherName is already open. Profile and cache are ready; use that window and click Play."
} else {
    Write-Host "Starting launcher: $launcherPathResolved"
    $startParams = @{
        FilePath = $launcherPathResolved
        WorkingDirectory = Split-Path -Parent $launcherPathResolved
    }
    if ($LauncherArguments.Count -gt 0) {
        $startParams.ArgumentList = $LauncherArguments
    }
    Start-Process @startParams
}
