[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$wrapper = Join-Path $PSScriptRoot 'Launch-HddOptimized.ps1'
$optisixTool = Join-Path $PSScriptRoot 'Manage-OptiSIXDiskCache.ps1'
if (-not (Test-Path -LiteralPath $wrapper -PathType Leaf)) {
    throw "Launch wrapper not found: $wrapper"
}
if (-not (Test-Path -LiteralPath $optisixTool -PathType Leaf)) {
    throw "OptiSIX cache tool not found: $optisixTool"
}

$testRoot = Join-Path $env:TEMP ('Gta6HddOptimizerTest-' + [guid]::NewGuid().ToString('N'))
$gameRoot = Join-Path $testRoot 'Game'
$terrain = Join-Path $gameRoot 'data\ttdb\terrain'
$cacheRoot = Join-Path $testRoot 'SSD'
$iniPath = Join-Path $gameRoot 'optisix.ini'
$launcher = Join-Path $env:SystemRoot 'System32\whoami.exe'
$cacheNames = @('optisix_cache.bin', 'optisix_cache.idx', 'optisix_disk.txt')
$testGameVolume = [IO.Path]::GetPathRoot($gameRoot)
$otherVolume = Get-CimInstance Win32_LogicalDisk |
    Where-Object { $_.DriveType -eq 3 -and $_.DeviceID -ine $testGameVolume.TrimEnd('\') } |
    Select-Object -First 1
if (-not $otherVolume) {
    throw 'The isolated cache-plan smoke test needs a second fixed volume to verify cross-volume protection.'
}
$optisixTestRoot = Join-Path (Join-Path $otherVolume.DeviceID '\') ('Gta6HddOptimizerTest-' + (Split-Path $testRoot -Leaf))
$optisixTestCacheRoot = Join-Path $optisixTestRoot 'optisix-cache'

New-Item -ItemType Directory -Force -Path $terrain | Out-Null
Set-Content -LiteralPath (Join-Path $terrain 'test-only.txt') -Value 'test-only' -Encoding ASCII
Set-Content -LiteralPath (Join-Path $gameRoot 'optisix_cache.bin') -Value 'fake-cache' -Encoding ASCII
Set-Content -LiteralPath (Join-Path $gameRoot 'optisix_cache.idx') -Value 'fake-index' -Encoding ASCII
Set-Content -LiteralPath (Join-Path $gameRoot 'optisix_disk.txt') -Value 'test-status' -Encoding ASCII
@'
[Shadows]
DisableGrassShadows=1
DisableMainShadows=1
DisableWorldContactShadows=1
DisablePedContactShadows=1
DisableLocalLightShadows=1
[Reflections]
DisableMirrors=1
DisableReflectionMap=1
DisableScreenSpaceReflections=1
[PostProcessing]
DisableAimVignette=1
DisableMotionBlur=1
DisableBloom=1
DisableLensFlares=1
DisableLightCoronas=1
DisableHeatHaze=1
DisableBlurredEdges=1
DisableTurbulentDistortion=1
DisableLocalExposure=1
[Lighting]
SunReduction=1
DisableAirGlow=1
Fullbright=1
DisableLocalLights=1
[LOD]
ViewDistanceReduction=3
VehicleLODReduction=3
LODReduction=3
[Textures]
TextureReduction=3
[Characters]
CharacterReduction=1
'@ | Set-Content -LiteralPath $iniPath -Encoding UTF8

try {
    & $wrapper -GameRoot $gameRoot -CacheRoot $cacheRoot -LauncherPath $launcher -Profile VisualSafe -CopyThreads 2
    $item = Get-Item -LiteralPath $terrain -Force
    if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0) {
        throw 'Expected a junction at the test terrain path.'
    }
    if (-not (Test-Path -LiteralPath (Join-Path $cacheRoot 'data\ttdb\terrain\test-only.txt'))) {
        throw 'The test file did not reach the SSD cache.'
    }
    $ini = Get-Content -LiteralPath $iniPath -Raw
    foreach ($expected in 'TextureReduction=1', 'ViewDistanceReduction=1', 'DisableMainShadows=0', 'DisableBloom=1') {
        if ($ini -notmatch [regex]::Escape($expected)) {
            throw "VisualSafe profile did not apply $expected"
        }
    }

    $cachePlan = & $optisixTool -GameRoot $gameRoot -CacheRoot $optisixTestCacheRoot -Action Enable -PlanOnly
    if (-not $cachePlan.NeedsElevation -or $cachePlan.Entries.Count -ne 3) {
        throw 'OptiSIX cache relocation plan did not find all three test cache/status files.'
    }
    if ($cachePlan.BytesToCopy -le 0 -or (Test-Path -LiteralPath $optisixTestCacheRoot)) {
        throw 'OptiSIX PlanOnly should report pending bytes without creating the SSD destination.'
    }
    if (Test-Path -LiteralPath (Join-Path $gameRoot 'optisix_cache.bin.hdd-original')) {
        throw 'PlanOnly unexpectedly changed the test game folder.'
    }

    $restorePlan = & $optisixTool -GameRoot $gameRoot -CacheRoot $optisixTestCacheRoot -Action Restore -PlanOnly
    if ($restorePlan.NeedsElevation -or $restorePlan.Entries.Count -ne 3) {
        throw 'OptiSIX Restore plan should not request admin when the test files are not linked.'
    }

    $sameVolumeRejected = $false
    try {
        & $optisixTool -GameRoot $gameRoot -CacheRoot (Join-Path $testRoot 'SameVolumeCache') -Action Enable -PlanOnly | Out-Null
    } catch {
        $sameVolumeRejected = $_.Exception.Message -match 'different volume'
    }
    if (-not $sameVolumeRejected) {
        throw 'OptiSIX cache tool did not reject a same-volume cache destination.'
    }

    New-Item -ItemType Directory -Force -Path $optisixTestCacheRoot | Out-Null
    foreach ($name in $cacheNames) {
        $sourcePath = Join-Path $gameRoot $name
        $targetPath = Join-Path $optisixTestCacheRoot $name
        Copy-Item -LiteralPath $sourcePath -Destination $targetPath
        $targetItem = Get-Item -LiteralPath $targetPath -Force
        $targetItem.LastWriteTimeUtc = (Get-Item -LiteralPath $sourcePath -Force).LastWriteTimeUtc.AddMinutes(-10)
    }
    $stalePlan = & $optisixTool -GameRoot $gameRoot -CacheRoot $optisixTestCacheRoot -Action Enable -PlanOnly
    if ($stalePlan.BytesToCopy -le 0) {
        throw 'OptiSIX cache plan did not detect stale same-size SSD test files.'
    }
    foreach ($name in $cacheNames) {
        $sourceItem = Get-Item -LiteralPath (Join-Path $gameRoot $name) -Force
        $targetItem = Get-Item -LiteralPath (Join-Path $optisixTestCacheRoot $name) -Force
        $targetItem.LastWriteTimeUtc = $sourceItem.LastWriteTimeUtc
    }
    $freshPlan = & $optisixTool -GameRoot $gameRoot -CacheRoot $optisixTestCacheRoot -Action Enable -PlanOnly
    if ($freshPlan.BytesToCopy -ne 0 -or -not $freshPlan.NeedsElevation) {
        throw 'OptiSIX cache plan should skip matching test files but still require links.'
    }

    & $wrapper -GameRoot $gameRoot -CacheRoot $cacheRoot -LauncherPath $launcher -Profile VisualSafe -HotCacheMode Hdd -CopyThreads 2
    $item = Get-Item -LiteralPath $terrain -Force
    if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
        throw 'Hdd mode left the test terrain junction active.'
    }
    if (-not (Test-Path -LiteralPath (Join-Path $terrain 'test-only.txt'))) {
        throw 'Hdd mode did not restore the original test terrain folder.'
    }
    if (Test-Path -LiteralPath "$terrain.hdd-original") {
        throw 'Hdd mode left the restored test backup folder parked.'
    }
    if (-not (Test-Path -LiteralPath (Join-Path $cacheRoot 'data\ttdb\terrain\test-only.txt'))) {
        throw 'Hdd mode unexpectedly deleted the inactive SSD test copy.'
    }

    Write-Host 'PASS: wrapper, HDD-mode restore, and OptiSIX cache plan verified in test-only folders; no real game/cache was touched.'
} finally {
    $terrainItem = Get-Item -LiteralPath $terrain -Force -ErrorAction SilentlyContinue
    if ($terrainItem -and (($terrainItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0)) {
        & $env:ComSpec /d /c "rmdir `"$terrain`"" | Out-Null
    }
    Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $optisixTestRoot -Recurse -Force -ErrorAction SilentlyContinue
}
