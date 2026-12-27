[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string] $GameRoot,

    [Parameter(Mandatory)]
    [string] $RelativePath,

    [Parameter(Mandatory)]
    [string] $CacheRoot,

    [ValidateRange(1, 8)]
    [int] $CopyThreads = 2,

    [ValidateSet('Enable', 'Disable', 'RemoveCache')]
    [string] $Action = 'Enable',

    [string] $LauncherPath,

    [string[]] $LauncherArguments = @()
)

$ErrorActionPreference = 'Stop'

if ([IO.Path]::IsPathRooted($RelativePath)) {
    throw 'RelativePath must be relative to GameRoot.'
}
$parts = $RelativePath -replace '/', '\' -split '\\'
if ($parts | Where-Object { $_ -eq '..' -or $_ -eq '.' -or $_ -eq '' }) {
    throw 'RelativePath must be a clean relative path without . or .. segments.'
}

$gameRootPath = (Resolve-Path -LiteralPath $GameRoot).Path.TrimEnd('\')
$cacheRootPath = [IO.Path]::GetFullPath($CacheRoot).TrimEnd('\')
if ($cacheRootPath -match '^[A-Za-z]:$') {
    throw 'CacheRoot must be a dedicated folder, not a drive root.'
}
$source = Join-Path $gameRootPath ($parts -join '\')
$destination = Join-Path $cacheRootPath ($parts -join '\')
$backup = "$source.hdd-original"
$log = Join-Path $cacheRootPath 'hdd-cache-copy.log'

$cachePrefix = $cacheRootPath.TrimEnd('\') + '\'
if (-not $destination.StartsWith($cachePrefix, [StringComparison]::OrdinalIgnoreCase)) {
    throw 'Resolved cache destination is outside CacheRoot.'
}

if (Get-Process -Name 'game_scarlett_master' -ErrorAction SilentlyContinue) {
    throw 'Close the game before changing hot-cache mode.'
}

function Get-SourceKind {
    if (-not (Test-Path -LiteralPath $source)) { return 'Missing' }
    $item = Get-Item -LiteralPath $source -Force
    if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { return 'Junction' }
    if ($item.PSIsContainer) { return 'Folder' }
    return 'Other'
}

function Get-FileMap([string] $Root) {
    $map = @{}
    foreach ($file in Get-ChildItem -LiteralPath $Root -File -Recurse -Force) {
        $relative = $file.FullName.Substring($Root.TrimEnd('\').Length).TrimStart('\')
        $map[$relative] = [long]$file.Length
    }
    return $map
}

function Test-CopiesMatch([string] $Left, [string] $Right) {
    if (-not (Test-Path -LiteralPath $Left -PathType Container) -or
        -not (Test-Path -LiteralPath $Right -PathType Container)) {
        return $false
    }
    $a = Get-FileMap $Left
    $b = Get-FileMap $Right
    if ($a.Count -eq 0 -or $a.Count -ne $b.Count) { return $false }
    foreach ($name in $a.Keys) {
        if (-not $b.ContainsKey($name) -or $a[$name] -ne $b[$name]) { return $false }
    }
    return $true
}

function Disable-HotCache {
    $kind = Get-SourceKind
    if ($kind -eq 'Junction') {
        if (-not (Test-Path -LiteralPath $backup -PathType Container)) {
            throw "HDD original is missing: $backup"
        }
        & $env:ComSpec /d /c "rmdir `"$source`""
        if ($LASTEXITCODE -ne 0) { throw 'Could not remove the junction; cache data was not touched.' }
        try {
            Rename-Item -LiteralPath $backup -NewName (Split-Path $source -Leaf)
        } catch {
            New-Item -ItemType Junction -Path $source -Target $destination | Out-Null
            throw
        }
    } elseif ($kind -eq 'Missing' -and (Test-Path -LiteralPath $backup -PathType Container)) {
        Rename-Item -LiteralPath $backup -NewName (Split-Path $source -Leaf)
    } elseif ($kind -eq 'Folder') {
        Write-Host 'The game is already using its HDD folder.'
    } else {
        throw "Cannot find a safe HDD original at $source or $backup"
    }
    Write-Host "HDD mode active. SSD copy kept at: $destination"
}

switch ($Action) {
    'Disable' {
        Disable-HotCache
        break
    }

    'RemoveCache' {
        Disable-HotCache
        if (-not (Test-Path -LiteralPath $destination -PathType Container)) {
            Write-Host 'The SSD copy is already absent.'
            break
        }
        $confirmation = Read-Host "Type DELETE to remove only the inactive SSD copy at $destination"
        if ($confirmation -cne 'DELETE') {
            Write-Host 'Not deleted. The HDD original and SSD copy are both kept.'
            break
        }
        $targetItem = Get-Item -LiteralPath $destination -Force
        if (($targetItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
            throw 'Cache destination is unexpectedly a reparse point; refusing deletion.'
        }
        Remove-Item -LiteralPath $destination -Recurse -Force
        Write-Host 'Inactive SSD copy deleted. HDD original remains.'
        break
    }

    'Enable' {
        if ((Get-SourceKind) -eq 'Junction') {
            Write-Host "SSD hot cache is already active: $destination"
            break
        }

        New-Item -ItemType Directory -Force -Path $cacheRootPath | Out-Null
        $kind = Get-SourceKind
        if ($kind -eq 'Folder') {
            $copySource = $source
        } elseif ($kind -eq 'Missing' -and (Test-Path -LiteralPath $backup -PathType Container)) {
            $copySource = $backup
        } else {
            throw "Cannot find the game folder or retained HDD original: $source"
        }

        New-Item -ItemType Directory -Force -Path (Split-Path $destination -Parent) | Out-Null
        Write-Host "Restartable copy: $copySource -> $destination"
        Write-Host "Log: $log"
        & robocopy.exe $copySource $destination /E /COPY:DAT /DCOPY:DAT /Z /R:3 /W:2 "/MT:$CopyThreads" /TEE /ETA "/LOG+:$log"
        if ($LASTEXITCODE -ge 8) {
            throw "Robocopy failed with exit code $LASTEXITCODE. Re-run the same command to resume."
        }

        if (-not (Test-CopiesMatch $copySource $destination)) {
            throw 'Copy verification failed by relative file name/size. Original was not switched.'
        }

        if ((Get-SourceKind) -eq 'Folder') {
            if (Test-Path -LiteralPath $backup) {
                throw "Backup path already exists; refusing to overwrite: $backup"
            }
            Rename-Item -LiteralPath $source -NewName (Split-Path $backup -Leaf)
        }
        New-Item -ItemType Junction -Path $source -Target $destination | Out-Null
        Write-Host "SSD hot cache active: $source -> $destination"
        Write-Host "HDD original retained: $backup"
        break
    }
}

if ($LauncherPath) {
    if ($Action -ne 'Enable') {
        throw 'LauncherPath can only be used with Action Enable.'
    }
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
