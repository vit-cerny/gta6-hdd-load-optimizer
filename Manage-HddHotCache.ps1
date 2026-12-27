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

if (-not [IO.Path]::IsPathRooted($CacheRoot)) {
    throw 'CacheRoot must be a full path to a local cache folder.'
}
$gameRootPath = (Resolve-Path -LiteralPath $GameRoot).Path.TrimEnd('\')
if (-not (Get-Item -LiteralPath $gameRootPath).PSIsContainer) {
    throw "GameRoot is not a folder: $gameRootPath"
}
$cacheRootPath = [IO.Path]::GetFullPath($CacheRoot).TrimEnd('\')
if ($cacheRootPath -match '^[A-Za-z]:$') {
    throw 'CacheRoot must be a dedicated folder, not a drive root.'
}
if ($cacheRootPath -notmatch '^[A-Za-z]:\\') {
    throw 'CacheRoot must be a local folder path with a drive letter.'
}
if ($cacheRootPath.Equals($gameRootPath, [StringComparison]::OrdinalIgnoreCase) -or
    $cacheRootPath.StartsWith($gameRootPath + '\', [StringComparison]::OrdinalIgnoreCase) -or
    $gameRootPath.StartsWith($cacheRootPath + '\', [StringComparison]::OrdinalIgnoreCase)) {
    throw 'CacheRoot must be a dedicated folder outside GameRoot so the cache cannot copy into the game folder or itself.'
}
$source = Join-Path $gameRootPath ($parts -join '\')
$destination = Join-Path $cacheRootPath ($parts -join '\')
$backup = "$source.hdd-original"
$log = Join-Path $cacheRootPath 'hdd-cache-copy.log'

$cachePrefix = $cacheRootPath.TrimEnd('\') + '\'
if (-not $destination.StartsWith($cachePrefix, [StringComparison]::OrdinalIgnoreCase)) {
    throw 'Resolved cache destination is outside CacheRoot.'
}

if (Get-Process -Name 'vodka', 'game_scarlett_master' -ErrorAction SilentlyContinue) {
    throw 'Close the game or VODKA launcher before changing hot-cache mode.'
}

function Get-SourceKind {
    $item = Get-Item -LiteralPath $source -Force -ErrorAction SilentlyContinue
    if (-not $item) { return 'Missing' }
    if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { return 'Junction' }
    if ($item.PSIsContainer) { return 'Folder' }
    return 'Other'
}

function Get-LinkTarget([IO.FileSystemInfo] $Item) {
    $raw = @($Item.Target) | Select-Object -First 1
    if (-not $raw) { return '' }
    $targetText = [string]$raw
    if ($targetText.StartsWith('\??\')) { $targetText = $targetText.Substring(4) }
    elseif ($targetText.StartsWith('\\?\')) { $targetText = $targetText.Substring(4) }
    if (-not [IO.Path]::IsPathRooted($targetText)) {
        $targetText = Join-Path (Split-Path -Parent $Item.FullName) $targetText
    }
    try { return [IO.Path]::GetFullPath($targetText).TrimEnd('\') } catch { return '' }
}

function Get-BytesToCopy([string] $CopySource, [string] $CacheDestination) {
    $existing = @{}
    if (Test-Path -LiteralPath $CacheDestination -PathType Container) {
        $destinationPrefix = $CacheDestination.TrimEnd('\').Length
        foreach ($file in Get-ChildItem -LiteralPath $CacheDestination -File -Recurse -Force) {
            $relative = $file.FullName.Substring($destinationPrefix).TrimStart('\')
            $existing[$relative] = [long]$file.Length
        }
    }
    [long]$needed = 0
    $sourcePrefix = $CopySource.TrimEnd('\').Length
    foreach ($file in Get-ChildItem -LiteralPath $CopySource -File -Recurse -Force) {
        $relative = $file.FullName.Substring($sourcePrefix).TrimStart('\')
        if (-not $existing.ContainsKey($relative) -or $existing[$relative] -ne [long]$file.Length) {
            $needed += [long]$file.Length
        }
    }
    return $needed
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
        $linkItem = Get-Item -LiteralPath $source -Force
        $linkTarget = Get-LinkTarget $linkItem
        & $env:ComSpec /d /c "rmdir `"$source`""
        if ($LASTEXITCODE -ne 0) { throw 'Could not remove the junction; cache data was not touched.' }
        try {
            Rename-Item -LiteralPath $backup -NewName (Split-Path $source -Leaf)
        } catch {
            $rollbackTarget = $destination
            if ($linkTarget) { $rollbackTarget = $linkTarget }
            New-Item -ItemType Junction -Path $source -Target $rollbackTarget | Out-Null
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
        $kind = Get-SourceKind
        if ($kind -eq 'Junction') {
            $linkItem = Get-Item -LiteralPath $source -Force
            $linkTarget = Get-LinkTarget $linkItem
            if (-not $linkTarget.Equals($destination, [StringComparison]::OrdinalIgnoreCase)) {
                throw "The existing junction at $source points to '$linkTarget', not the selected cache destination '$destination'. Use the matching CacheRoot or run Action Disable first."
            }
            Write-Host "SSD hot cache is already active: $destination"
            break
        }

        if ($kind -eq 'Folder') {
            $copySource = $source
        } elseif ($kind -eq 'Missing' -and (Test-Path -LiteralPath $backup -PathType Container)) {
            $copySource = $backup
        } else {
            throw "Cannot find the game folder or retained HDD original: $source"
        }

        $bytesToCopy = Get-BytesToCopy $copySource $destination
        $driveId = $cacheRootPath.Substring(0, 2)
        $volume = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$driveId'" -ErrorAction SilentlyContinue
        if (-not $volume) { throw "Could not check free space on $driveId." }
        $requiredFree = $bytesToCopy + 1GB
        if ([uint64]$volume.FreeSpace -lt [uint64]$requiredFree) {
            throw ("Not enough free space on {0} for the hot-cache copy plus 1 GiB headroom (need about {1:N2} GiB, free {2:N2} GiB)." -f $driveId, ($requiredFree / 1GB), ($volume.FreeSpace / 1GB))
        }

        New-Item -ItemType Directory -Force -Path $cacheRootPath | Out-Null
        New-Item -ItemType Directory -Force -Path (Split-Path $destination -Parent) | Out-Null
        Write-Host "Restartable copy: $copySource -> $destination"
        Write-Host "Log: $log"
        & robocopy.exe $copySource $destination /E /COPY:DAT /DCOPY:DAT /Z /R:3 /W:2 "/MT:$CopyThreads" /TEE /ETA "/LOG+:$log"
        if ($LASTEXITCODE -ge 8) {
            throw "Robocopy failed with exit code $LASTEXITCODE. Re-run the same command to resume."
        }

        if ((Get-SourceKind) -ne $kind) {
            throw 'The game source folder changed while copying; refusing to switch.'
        }
        if (-not (Test-CopiesMatch $copySource $destination)) {
            throw 'Copy verification failed by relative file name/size. Original was not switched.'
        }

        $renamedOriginal = $false
        if ($kind -eq 'Folder') {
            if (Test-Path -LiteralPath $backup) {
                throw "Backup path already exists; refusing to overwrite: $backup"
            }
            Rename-Item -LiteralPath $source -NewName (Split-Path $backup -Leaf)
            $renamedOriginal = $true
        }
        try {
            New-Item -ItemType Junction -Path $source -Target $destination | Out-Null
        } catch {
            if ($renamedOriginal -and -not (Test-Path -LiteralPath $source) -and
                (Test-Path -LiteralPath $backup -PathType Container)) {
                Rename-Item -LiteralPath $backup -NewName (Split-Path $source -Leaf)
            }
            throw
        }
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
