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

    [ValidateRange(1, 8)]
    [int] $CopyThreads = 2,

    [string[]] $LauncherArguments = @()
)

$ErrorActionPreference = 'Stop'
$gameRootPath = (Resolve-Path -LiteralPath $GameRoot).Path
if (-not (Test-Path -LiteralPath $LauncherPath -PathType Leaf)) {
    throw "Launcher was not found: $LauncherPath"
}
if (Get-Process -Name 'vodka', 'game_scarlett_master' -ErrorAction SilentlyContinue) {
    throw 'A VODKA/game process is still running. Exit the game or shader preparation normally, then run this pre-launch setup.'
}

$manager = Join-Path $PSScriptRoot 'Manage-HddHotCache.ps1'
$qualityTool = Join-Path $PSScriptRoot 'Set-HddQualityProfile.ps1'
foreach ($tool in $manager, $qualityTool) {
    if (-not (Test-Path -LiteralPath $tool -PathType Leaf)) {
        throw "Required helper is missing: $tool"
    }
}

Write-Host 'Checking/enabling the selected SSD hot-folder cache...'
& $manager -GameRoot $gameRootPath -RelativePath 'data\ttdb\terrain' -CacheRoot $CacheRoot -CopyThreads $CopyThreads -Action Enable
if ($LASTEXITCODE -ge 8) { throw "Hot-cache copy failed with Robocopy exit code $LASTEXITCODE." }

Write-Host "Applying the $Profile pre-launch profile..."
& $qualityTool -GameRoot $gameRootPath -Profile $Profile

$launcherName = [IO.Path]::GetFileNameWithoutExtension($LauncherPath)
if (Get-Process -Name $launcherName -ErrorAction SilentlyContinue) {
    Write-Host "$launcherName is already open. Profile and cache are ready; use that window and click Play."
} else {
    Write-Host "Starting launcher: $LauncherPath"
    if ($LauncherArguments.Count -gt 0) {
        Start-Process -FilePath $LauncherPath -ArgumentList $LauncherArguments
    } else {
        Start-Process -FilePath $LauncherPath
    }
}
