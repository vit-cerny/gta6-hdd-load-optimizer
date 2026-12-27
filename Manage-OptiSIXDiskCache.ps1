[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string] $GameRoot,

    [Parameter(Mandatory)]
    [string] $CacheRoot,

    [ValidateSet('Enable', 'Restore')]
    [string] $Action = 'Enable',

    [switch] $PlanOnly
)

$ErrorActionPreference = 'Stop'
$gameRootPath = (Resolve-Path -LiteralPath $GameRoot).Path.TrimEnd('\')
$cacheRootPath = [IO.Path]::GetFullPath($CacheRoot).TrimEnd('\')
$gameVolume = [IO.Path]::GetPathRoot($gameRootPath)
$cacheVolume = [IO.Path]::GetPathRoot($cacheRootPath)
if ($gameVolume -ieq $cacheVolume) {
    throw 'The OptiSIX cache must be on a different volume from the game.'
}
if ($cacheRootPath -match '^[A-Za-z]:$' -or
    $cacheRootPath.StartsWith($gameRootPath + '\', [StringComparison]::OrdinalIgnoreCase)) {
    throw 'CacheRoot must be a dedicated folder outside GameRoot, not a drive root or game subfolder.'
}
if (Get-Process -Name 'vodka', 'game_scarlett_master' -ErrorAction SilentlyContinue) {
    throw 'A VODKA/game process is still running. Exit the game or shader preparation normally before relocating the cache.'
}

$names = @('optisix_cache.bin', 'optisix_cache.idx', 'optisix_disk.txt')
$entries = [Collections.Generic.List[object]]::new()
foreach ($name in $names) {
    $source = Join-Path $gameRootPath $name
    $target = Join-Path $cacheRootPath $name
    $backup = "$source.hdd-original"
    $item = Get-Item -LiteralPath $source -Force -ErrorAction SilentlyContinue
    if (-not $item) {
        if (Test-Path -LiteralPath $backup) {
            throw "An original cache file is parked but its live path is missing: $backup"
        }
        continue
    }
    if ($item.PSIsContainer) {
        throw "Expected a file, found a folder: $source"
    }
    if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
        $linkTarget = [IO.Path]::GetFullPath([string]$item.Target)
        if (-not $linkTarget.Equals($target, [StringComparison]::OrdinalIgnoreCase)) {
            throw "Unexpected reparse point at $source; refusing to replace it."
        }
        if (-not (Test-Path -LiteralPath $backup -PathType Leaf)) {
            throw "The active SSD link has no retained HDD original: $backup"
        }
        $targetItem = Get-Item -LiteralPath $target -Force -ErrorAction SilentlyContinue
        if (-not $targetItem -or $targetItem.PSIsContainer) {
            throw "The active SSD link target is missing: $target"
        }
        $entries.Add([pscustomobject]@{
            Name = $name; Source = $source; Target = $target; Backup = $backup
            State = 'Linked'; Length = [long]$targetItem.Length
        })
        continue
    }
    if (Test-Path -LiteralPath $backup) {
        throw "Backup already exists; refusing to overwrite: $backup"
    }
    $targetItem = Get-Item -LiteralPath $target -Force -ErrorAction SilentlyContinue
    if ($targetItem) {
        if ($targetItem.PSIsContainer) {
            throw "Expected a file at the SSD target, found a folder: $target"
        }
        if (($targetItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
            throw "The SSD target is unexpectedly a reparse point; refusing to overwrite it: $target"
        }
    }
    $entries.Add([pscustomobject]@{
        Name = $name; Source = $source; Target = $target; Backup = $backup
        State = 'File'; Length = [long]$item.Length
        SourceWriteTimeUtc = $item.LastWriteTimeUtc
        TargetLength = if ($targetItem) { [long]$targetItem.Length } else { $null }
        TargetWriteTimeUtc = if ($targetItem) { $targetItem.LastWriteTimeUtc } else { $null }
    })
}
if ($entries.Count -eq 0) {
    throw "No OptiSIX cache/status files were found in $gameRootPath."
}

$pendingLinks = @($entries | Where-Object State -eq 'File')
$linked = @($entries | Where-Object State -eq 'Linked')
$filesToCopy = @($pendingLinks | Where-Object {
    $null -eq $_.TargetLength -or
    [long]$_.TargetLength -ne [long]$_.Length -or
    $_.TargetWriteTimeUtc -ne $_.SourceWriteTimeUtc
})
$bytesToCopy = [long](($filesToCopy | Measure-Object -Property Length -Sum).Sum)
$needsElevation = if ($Action -eq 'Enable') {
    $pendingLinks.Count -gt 0
} else {
    $linked.Count -gt 0
}

if ($Action -eq 'Restore') {
    foreach ($entry in $linked) {
        if (-not (Test-Path -LiteralPath $entry.Backup -PathType Leaf)) {
            throw "Cannot restore; retained HDD original is missing: $($entry.Backup)"
        }
    }
}

if ($PlanOnly) {
    Write-Host ("Action: {0}; cache folder: {1}; files found: {2}; bytes to copy: {3:N0}; admin required: {4}" -f
        $Action, $cacheRootPath, $entries.Count, $bytesToCopy, $needsElevation)
    foreach ($entry in $entries) {
        Write-Host ("  {0}: {1} ({2:N0} bytes)" -f $entry.Name, $entry.State, $entry.Length)
    }
    [pscustomobject]@{
        Action = $Action
        CacheRoot = $cacheRootPath
        NeedsElevation = [bool]$needsElevation
        BytesToCopy = $bytesToCopy
        Entries = @($entries)
    }
    return
}

if ($Action -eq 'Enable' -and $pendingLinks.Count -eq 0) {
    Write-Host "OptiSIX cache is already linked to the SSD: $cacheRootPath"
    return
}
if ($Action -eq 'Restore' -and $linked.Count -eq 0) {
    Write-Host 'OptiSIX cache is already using its original HDD files.'
    return
}

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Administrator rights are required for file symbolic links. Run through Launch-HddOptimized.ps1 or as Administrator.'
}

if ($Action -eq 'Enable') {
    if ($filesToCopy.Count -gt 0) {
        $driveId = $cacheVolume.TrimEnd('\')
        $volume = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$driveId'" -ErrorAction SilentlyContinue
        if (-not $volume) { throw "Could not check free space on $driveId" }
        if ($volume.FreeSpace -lt ($bytesToCopy + 1GB)) {
            throw 'Not enough free SSD space for the cache copy plus 1 GB of headroom.'
        }

        New-Item -ItemType Directory -Force -Path $cacheRootPath | Out-Null
        $copyLog = Join-Path $cacheRootPath 'optisix-cache-copy.log'
        $copyNames = @($filesToCopy | ForEach-Object Name)
        Write-Host ("Restartable single-thread copy of {0:N2} GB from HDD to SSD; HDD originals remain in place until verification." -f ($bytesToCopy / 1GB))
        & robocopy.exe $gameRootPath $cacheRootPath @copyNames /Z /R:2 /W:2 /MT:1 /COPY:DAT /DCOPY:DAT /TEE /ETA "/LOG+:$copyLog"
        if ($LASTEXITCODE -ge 8) {
            throw "Robocopy failed with exit code $LASTEXITCODE. Originals were not changed; rerun to resume."
        }
        foreach ($entry in $filesToCopy) {
            $destinationItem = Get-Item -LiteralPath $entry.Target -Force -ErrorAction Stop
            if ($destinationItem.Length -ne $entry.Length) {
                throw "SSD cache copy size verification failed for $($entry.Name). HDD original is unchanged."
            }
        }
    }

    $changed = [Collections.Generic.List[object]]::new()
    try {
        foreach ($entry in $pendingLinks) {
            if (-not (Test-Path -LiteralPath $entry.Target -PathType Leaf)) {
                throw "Verified SSD cache file is missing: $($entry.Target)"
            }
            if ((Get-Item -LiteralPath $entry.Target -Force).Length -ne $entry.Length) {
                throw "SSD cache file size does not match the HDD original: $($entry.Name)"
            }
            Move-Item -LiteralPath $entry.Source -Destination $entry.Backup
            $changed.Add($entry)
            New-Item -ItemType SymbolicLink -Path $entry.Source -Target $entry.Target | Out-Null
            $link = Get-Item -LiteralPath $entry.Source -Force
            if (($link.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0 -or
                -not ([IO.Path]::GetFullPath([string]$link.Target).Equals($entry.Target, [StringComparison]::OrdinalIgnoreCase))) {
                throw "Could not verify the SSD link for $($entry.Name)"
            }
        }
    } catch {
        for ($i = $changed.Count - 1; $i -ge 0; $i--) {
            $entry = $changed[$i]
            $live = Get-Item -LiteralPath $entry.Source -Force -ErrorAction SilentlyContinue
            if ($live -and (($live.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0)) {
                Remove-Item -LiteralPath $entry.Source -Force
            }
            if ((Test-Path -LiteralPath $entry.Backup -PathType Leaf) -and
                -not (Test-Path -LiteralPath $entry.Source)) {
                Move-Item -LiteralPath $entry.Backup -Destination $entry.Source
            }
        }
        throw
    }
    Write-Host "OptiSIX cache now points to SSD: $cacheRootPath"
    Write-Host 'The original HDD cache files are retained as *.hdd-original; Restore switches back without deleting SSD copies.'
    return
}

$touched = [Collections.Generic.List[object]]::new()
try {
    foreach ($entry in $linked) {
        $touched.Add($entry)
        Remove-Item -LiteralPath $entry.Source -Force
        Move-Item -LiteralPath $entry.Backup -Destination $entry.Source
    }
} catch {
    for ($i = $touched.Count - 1; $i -ge 0; $i--) {
        $entry = $touched[$i]
        $live = Get-Item -LiteralPath $entry.Source -Force -ErrorAction SilentlyContinue
        if ($live -and (($live.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0) -and
            -not (Test-Path -LiteralPath $entry.Backup)) {
            Move-Item -LiteralPath $entry.Source -Destination $entry.Backup
            $live = $null
        }
        if (-not $live -and (Test-Path -LiteralPath $entry.Backup -PathType Leaf)) {
            New-Item -ItemType SymbolicLink -Path $entry.Source -Target $entry.Target | Out-Null
        }
    }
    throw
}
Write-Host "Restored OptiSIX's retained HDD cache files. SSD copies remain at $cacheRootPath."
