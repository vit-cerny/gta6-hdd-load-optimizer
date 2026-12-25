[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string] $GameRoot,

    [Parameter(Mandatory)]
    [string] $CacheRoot,

    [Parameter(Mandatory)]
    [string] $LauncherPath,

    [ValidateSet('Menu', 'Subtle', 'Balanced', 'HddMax')]
    [string] $Profile = 'Subtle',

    [string[]] $LauncherArguments = @()
)

$ErrorActionPreference = 'Stop'
$gameRootPath = (Resolve-Path -LiteralPath $GameRoot).Path
if (-not (Test-Path -LiteralPath $LauncherPath -PathType Leaf)) {
    throw "Launcher was not found: $LauncherPath"
}

$manager = Join-Path $PSScriptRoot 'Manage-HddHotCache.ps1'
$qualityTool = Join-Path $PSScriptRoot 'Set-HddQualityProfile.ps1'
foreach ($tool in $manager, $qualityTool) {
    if (-not (Test-Path -LiteralPath $tool -PathType Leaf)) {
        throw "Required helper is missing: $tool"
    }
}

Write-Host 'Checking/enabling the selected SSD hot-folder cache...'
& $manager -GameRoot $gameRootPath -RelativePath 'data\ttdb\terrain' -CacheRoot $CacheRoot -Action Enable
if ($LASTEXITCODE -ge 8) { throw "Hot-cache copy failed with Robocopy exit code $LASTEXITCODE." }

Write-Host "Applying the $Profile pre-launch profile..."
& $qualityTool -GameRoot $gameRootPath -Profile $Profile

Write-Host "Starting launcher: $LauncherPath"
Start-Process -FilePath $LauncherPath -ArgumentList $LauncherArguments
