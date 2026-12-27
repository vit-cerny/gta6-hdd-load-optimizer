[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$wrapper = Join-Path $PSScriptRoot 'Launch-HddOptimized.ps1'
$manager = Join-Path $PSScriptRoot 'Manage-HddHotCache.ps1'
$optisixTool = Join-Path $PSScriptRoot 'Manage-OptiSIXDiskCache.ps1'
foreach ($required in $wrapper, $manager, $optisixTool) {
    if (-not (Test-Path -LiteralPath $required -PathType Leaf)) {
        throw "Required helper not found: $required"
    }
}

$testId = [guid]::NewGuid().ToString('N')
$testRoot = Join-Path $env:TEMP "Gta6HddOptimizerTest-$testId"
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
$optisixTestRoot = Join-Path ($otherVolume.DeviceID + '\') "Gta6HddOptimizerTest-$testId"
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
    & $wrapper -GameRoot $gameRoot -CacheRoot $cacheRoot -LauncherPath $launcher -Profile VisualSafe -HotCacheMode Ssd -CopyThreads 2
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

    & $wrapper -GameRoot $gameRoot -CacheRoot $cacheRoot -LauncherPath $launcher -Profile VisualSafe -HotCacheMode Hdd -CopyThreads 2
    $terrainItem = Get-Item -LiteralPath $terrain -Force
    if (($terrainItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0 -or -not $terrainItem.PSIsContainer) {
        throw 'HDD mode did not restore a real terrain folder.'
    }
    if (-not (Test-Path -LiteralPath (Join-Path $terrain 'test-only.txt') -PathType Leaf)) {
        throw 'HDD mode did not restore the original terrain file.'
    }
    if (Test-Path -LiteralPath "$terrain.hdd-original") {
        throw 'HDD mode left the backup folder behind after restoring the HDD original.'
    }
    if (-not (Test-Path -LiteralPath (Join-Path $cacheRoot 'data\ttdb\terrain\test-only.txt') -PathType Leaf)) {
        throw 'HDD mode should keep the inactive SSD copy for later.'
    }
    $cacheFileItem = Get-Item -LiteralPath (Join-Path $gameRoot 'optisix_cache.bin') -Force
    if (($cacheFileItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
        throw 'HDD mode unexpectedly linked the test OptiSIX cache file.'
    }

    & $wrapper -GameRoot $gameRoot -CacheRoot $cacheRoot -LauncherPath $launcher -Profile VisualSafe -HotCacheMode Ssd -CopyThreads 2
    $item = Get-Item -LiteralPath $terrain -Force
    if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0) {
        throw 'Switching back to SSD mode did not restore the terrain junction.'
    }
    if (-not (Test-Path -LiteralPath "$terrain.hdd-original" -PathType Container)) {
        throw 'Switching back to SSD mode did not retain the HDD original.'
    }

    $conflictRejected = $false
    try {
        & $wrapper -GameRoot $gameRoot -CacheRoot $cacheRoot -LauncherPath $launcher -Profile VisualSafe -HotCacheMode Hdd -MoveOptiSIXCache
    } catch {
        $conflictRejected = $_.Exception.Message -match 'cannot be combined'
    }
    if (-not $conflictRejected) {
        throw 'Wrapper did not reject combining HDD-only mode with MoveOptiSIXCache.'
    }
    $item = Get-Item -LiteralPath $terrain -Force
    if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0) {
        throw 'Rejected option combination should not change the active cache state.'
    }

    $overlapRejected = $false
    try {
        & $manager -GameRoot $gameRoot -RelativePath 'data\ttdb\terrain' -CacheRoot (Join-Path $gameRoot 'HotCache') -Action Enable
    } catch {
        $overlapRejected = $_.Exception.Message -match 'outside GameRoot'
    }
    if (-not $overlapRejected) {
        throw 'Hot-cache manager did not reject a CacheRoot inside GameRoot.'
    }
    if (Test-Path -LiteralPath (Join-Path $gameRoot 'HotCache')) {
        throw 'Rejected CacheRoot inside GameRoot should not be created.'
    }

    $otherCacheRoot = Join-Path $testRoot 'OtherSSD'
    $otherTerrain = Join-Path $otherCacheRoot 'data\ttdb\terrain'
    New-Item -ItemType Directory -Force -Path $otherTerrain | Out-Null
    Set-Content -LiteralPath (Join-Path $otherTerrain 'test-only.txt') -Value 'test-only' -Encoding ASCII
    $mismatchRejected = $false
    try {
        & $manager -GameRoot $gameRoot -RelativePath 'data\ttdb\terrain' -CacheRoot $otherCacheRoot -Action Enable
    } catch {
        $mismatchRejected = $_.Exception.Message -match 'points to .*selected cache destination'
    }
    if (-not $mismatchRejected) {
        throw 'Hot-cache manager did not reject an existing junction aimed at a different CacheRoot.'
    }
    if (-not (Test-Path -LiteralPath (Join-Path $terrain 'test-only.txt') -PathType Leaf)) {
        throw 'Rejected mismatched CacheRoot should leave the existing junction untouched.'
    }

    & $wrapper -GameRoot $gameRoot -CacheRoot $cacheRoot -LauncherPath $launcher -Profile VisualSafe -HotCacheMode Hdd -CopyThreads 2
    & $wrapper -GameRoot $gameRoot -CacheRoot $cacheRoot -LauncherPath $launcher -Profile VisualSafe -HotCacheMode Hdd -CopyThreads 2
    $terrainItem = Get-Item -LiteralPath $terrain -Force
    if (($terrainItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
        throw 'Repeated HDD-only mode should stay on the HDD folder.'
    }
    if (-not (Test-Path -LiteralPath (Join-Path $cacheRoot 'data\ttdb\terrain\test-only.txt') -PathType Leaf)) {
        throw 'Repeated HDD-only mode should keep the inactive SSD copy.'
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
        $targetItem.LastWriteTimeUtc = $sourceItem.LastWriteTimeUtc.AddSeconds(1)
    }
    $freshPlan = & $optisixTool -GameRoot $gameRoot -CacheRoot $optisixTestCacheRoot -Action Enable -PlanOnly
    if ($freshPlan.BytesToCopy -ne 0 -or -not $freshPlan.NeedsElevation) {
        throw 'OptiSIX cache plan should skip matching test files within filesystem timestamp tolerance but still require links.'
    }

    $parkedSource = Join-Path $gameRoot 'optisix_cache.bin'
    $parkedBackup = "$parkedSource.hdd-original"
    Move-Item -LiteralPath $parkedSource -Destination $parkedBackup
    $parkedEnablePlan = & $optisixTool -GameRoot $gameRoot -CacheRoot $optisixTestCacheRoot -Action Enable -PlanOnly
    if (-not $parkedEnablePlan.NeedsElevation -or $parkedEnablePlan.BytesToCopy -ne 0 -or
        @($parkedEnablePlan.Entries | Where-Object State -eq 'Parked').Count -ne 1) {
        throw 'OptiSIX Enable plan did not recognize a parked HDD cache original.'
    }
    if ((Test-Path -LiteralPath $parkedSource) -or -not (Test-Path -LiteralPath $parkedBackup -PathType Leaf)) {
        throw 'PlanOnly should not move a parked OptiSIX cache file.'
    }
    $parkedRestorePlan = & $optisixTool -GameRoot $gameRoot -CacheRoot $optisixTestCacheRoot -Action Restore -PlanOnly
    if (-not $parkedRestorePlan.NeedsElevation) {
        throw 'OptiSIX Restore plan should flag a parked HDD cache original for recovery.'
    }
    & $optisixTool -GameRoot $gameRoot -CacheRoot $optisixTestCacheRoot -Action Restore
    if (-not (Test-Path -LiteralPath $parkedSource -PathType Leaf) -or (Test-Path -LiteralPath $parkedBackup)) {
        throw 'OptiSIX Restore did not recover the parked HDD cache original.'
    }

    Write-Host 'PASS: wrapper, hot-cache modes, and OptiSIX cache plan verified in test-only folders; no real game/cache was touched.'
} finally {
    $terrainItem = Get-Item -LiteralPath $terrain -Force -ErrorAction SilentlyContinue
    if ($terrainItem -and (($terrainItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0)) {
        & $env:ComSpec /d /c "rmdir `"$terrain`"" | Out-Null
    }
    Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $optisixTestRoot -Recurse -Force -ErrorAction SilentlyContinue
}
