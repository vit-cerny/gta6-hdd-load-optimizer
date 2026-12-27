[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string] $GameRoot,

[ValidateSet('Menu', 'VisualSafe', 'Subtle', 'Balanced', 'HddMax', 'Restore')]
    [string] $Profile = 'Menu',

    [string] $LauncherPath,

    [string[]] $LauncherArguments = @()
)

$ErrorActionPreference = 'Stop'
$gameRootPath = (Resolve-Path -LiteralPath $GameRoot).Path.TrimEnd('\')
$iniPath = Join-Path $gameRootPath 'optisix.ini'
if (-not (Test-Path -LiteralPath $iniPath -PathType Leaf)) {
    throw "OptiSIX config not found: $iniPath. This tool changes settings only; it does not install OptiSIX."
}
if (Get-Process -Name 'vodka', 'game_scarlett_master' -ErrorAction SilentlyContinue) {
    throw 'A VODKA/game process is still running. Exit the game normally before changing its launch profile.'
}

$profiles = @{
    VisualSafe = @{
        TextureReduction = 1
        ViewDistanceReduction = 1
        VehicleLODReduction = 1
        LODReduction = 1
        CharacterReduction = 0
    }
    Subtle = @{
        TextureReduction = 1
        ViewDistanceReduction = 1
        VehicleLODReduction = 1
        LODReduction = 1
        CharacterReduction = 0
    }
    Balanced = @{
        TextureReduction = 2
        ViewDistanceReduction = 2
        VehicleLODReduction = 2
        LODReduction = 2
        CharacterReduction = 1
    }
    HddMax = @{
        TextureReduction = 2
        ViewDistanceReduction = 3
        VehicleLODReduction = 3
        LODReduction = 3
        CharacterReduction = 1
    }
}

$visualDefaults = @{
    Shadows = @{
        DisableMainShadows = 0
        DisableWorldContactShadows = 0
        DisablePedContactShadows = 0
    }
}

if ($Profile -eq 'Menu') {
    Write-Host 'Choose a pre-launch quality profile:'
    Write-Host '1. VisualSafe - subtle texture/LOD reductions; restore scene/character shadows'
    Write-Host '2. Subtle     - mild LOD/mip reductions; keep current visual toggles'
    Write-Host '3. Balanced   - coarser nearby textures and shorter LODs'
    Write-Host '4. HDD-Max    - strongest listed profile; visibly shorter LODs'
    Write-Host '5. Restore    - restore the newest tool-created backup'
    switch (Read-Host 'Choose 1, 2, 3, or 4') {
        '1' { $Profile = 'VisualSafe' }
        '2' { $Profile = 'Subtle' }
        '3' { $Profile = 'Balanced' }
        '4' { $Profile = 'HddMax' }
        '5' { $Profile = 'Restore' }
        default { Write-Host 'No changes made.'; exit 0 }
    }
}

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
if ($Profile -eq 'Restore') {
    $previous = Get-ChildItem -LiteralPath (Split-Path $iniPath -Parent) -Filter 'optisix.ini.bak-*' -File |
        Where-Object { $_.Name -match '^optisix\.ini\.bak-\d{8}-\d{6}(?:-\d{3})?$' } |
        Sort-Object LastWriteTime -Descending |
        Select-Object -First 1
    if (-not $previous) { throw 'No optisix.ini.bak-* backup was found.' }
    Copy-Item -LiteralPath $iniPath -Destination "$iniPath.bak-before-restore-$stamp" -Force
    Copy-Item -LiteralPath $previous.FullName -Destination $iniPath -Force
    Write-Host "Restored $iniPath from $($previous.Name)"
} else {
    if ($Profile -eq 'Balanced' -or $Profile -eq 'HddMax') {
        Write-Warning 'TextureReduction=2 forces a coarse band even nearby and may affect some missions or the wardrobe.'
    }
    if ($Profile -eq 'VisualSafe') {
        Write-Host 'VisualSafe restores main/contact shadows and leaves bloom, exposure, and other visual toggles unchanged.'
    }
    $lines = [Collections.Generic.List[string]]::new()
    foreach ($line in Get-Content -LiteralPath $iniPath) { $lines.Add($line) }
    $section = ''
    $found = @{}
    foreach ($key in $profiles[$Profile].Keys) { $found[$key] = $false }
    $visualFound = @{}
    if ($Profile -eq 'VisualSafe') {
        foreach ($sectionName in $visualDefaults.Keys) {
            foreach ($key in $visualDefaults[$sectionName].Keys) {
                $visualFound["$sectionName/$key"] = $false
            }
        }
    }
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match '^\s*\[([^\]]+)\]\s*$') {
            $section = $matches[1]
            continue
        }
        if ($section -eq 'Textures' -and $lines[$i] -match '^\s*TextureReduction\s*=') {
            $lines[$i] = "TextureReduction=$($profiles[$Profile].TextureReduction)"
            $found.TextureReduction = $true
        } elseif ($section -eq 'LOD' -and $lines[$i] -match '^\s*(ViewDistanceReduction|VehicleLODReduction|LODReduction)\s*=') {
            $key = $matches[1]
            $lines[$i] = "$key=$($profiles[$Profile][$key])"
            $found[$key] = $true
        } elseif ($section -eq 'Characters' -and $lines[$i] -match '^\s*CharacterReduction\s*=') {
            $lines[$i] = "CharacterReduction=$($profiles[$Profile].CharacterReduction)"
            $found.CharacterReduction = $true
        }
        if ($Profile -eq 'VisualSafe' -and $visualDefaults.ContainsKey($section) -and
            $lines[$i] -match '^\s*([^=]+)\s*=') {
            $key = $matches[1].Trim()
            if ($visualDefaults[$section].ContainsKey($key)) {
                $lines[$i] = "$key=$($visualDefaults[$section][$key])"
                $visualFound["$section/$key"] = $true
            }
        }
    }
    $missing = @($found.Keys | Where-Object { -not $found[$_] })
    if ($missing.Count -gt 0) { throw "Required OptiSIX keys missing: $($missing -join ', ')" }
    $missingVisual = @($visualFound.Keys | Where-Object { -not $visualFound[$_] })
    if ($missingVisual.Count -gt 0) {
        throw "VisualSafe cannot safely find required settings: $($missingVisual -join ', ')"
    }

    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
    $backupPath = "$iniPath.bak-$stamp"
    if (Test-Path -LiteralPath $backupPath) { throw "Backup already exists; refusing to overwrite: $backupPath" }
    Copy-Item -LiteralPath $iniPath -Destination $backupPath
    Set-Content -LiteralPath $iniPath -Value $lines -Encoding UTF8
    Write-Host "Applied $Profile profile to $iniPath"
    $profiles[$Profile].GetEnumerator() | Sort-Object Name | ForEach-Object {
        Write-Host ("  {0}={1}" -f $_.Key, $_.Value)
    }
    Write-Host "Backup: $backupPath"
}

if ($LauncherPath) {
    if (-not (Test-Path -LiteralPath $LauncherPath -PathType Leaf)) {
        throw "Launcher was not found: $LauncherPath"
    }
    $launcherPathResolved = (Resolve-Path -LiteralPath $LauncherPath).Path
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
