[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$wrapper = Join-Path $PSScriptRoot 'Launch-HddOptimized.ps1'
if (-not (Test-Path -LiteralPath $wrapper -PathType Leaf)) {
    throw "Launch wrapper not found: $wrapper"
}

$testRoot = Join-Path $env:TEMP ('Gta6HddOptimizerTest-' + [guid]::NewGuid().ToString('N'))
$gameRoot = Join-Path $testRoot 'Game'
$terrain = Join-Path $gameRoot 'data\ttdb\terrain'
$cacheRoot = Join-Path $testRoot 'SSD'
$iniPath = Join-Path $gameRoot 'optisix.ini'
$launcher = Join-Path $env:SystemRoot 'System32\whoami.exe'

New-Item -ItemType Directory -Force -Path $terrain | Out-Null
Set-Content -LiteralPath (Join-Path $terrain 'test-only.txt') -Value 'test-only' -Encoding ASCII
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
    Write-Host 'PASS: wrapper created and verified a test-only hot-folder junction, applied VisualSafe, and launched the test executable.'
} finally {
    Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue
}
