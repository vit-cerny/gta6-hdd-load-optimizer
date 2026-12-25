[CmdletBinding()]
param(
    [string] $GameRoot,
    [string] $VODKAConfigPath = (Join-Path $env:APPDATA 'app.skuza.vodka\launcher-config.json'),
    [ValidateRange(1, 10)]
    [int] $RefreshSeconds = 1
)

$ErrorActionPreference = 'Stop'

if (-not $GameRoot -and (Test-Path -LiteralPath $VODKAConfigPath)) {
    try {
        $config = Get-Content -LiteralPath $VODKAConfigPath -Raw | ConvertFrom-Json
        $GameRoot = $config.paths.gameDir
        $cacheDir = $config.paths.cacheDir
    } catch {
        Write-Warning "Could not read VODKA config: $_"
    }
}
if (-not $GameRoot) {
    $GameRoot = Read-Host 'Enter the game folder used by your launcher'
}
if (-not $cacheDir -and (Test-Path -LiteralPath $VODKAConfigPath)) {
    try { $cacheDir = (Get-Content -LiteralPath $VODKAConfigPath -Raw | ConvertFrom-Json).paths.cacheDir } catch {}
}
if (-not $cacheDir) { $cacheDir = '(not configured through VODKA)' }

$hotPath = Join-Path $GameRoot 'data\ttdb\terrain'
$hotItem = Get-Item -LiteralPath $hotPath -Force -ErrorAction SilentlyContinue
$hotTarget = if ($hotItem -and (($hotItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0)) {
    $hotItem.Target
} else {
    '(ordinary game folder on its current drive)'
}
$hddBackup = "$hotPath.hdd-original"
$logPath = Join-Path $env:APPDATA 'app.skuza.vodka\logs\launcher.log'

function Format-Rate([long] $BytesPerSecond) {
    if ($BytesPerSecond -ge 1GB) { return ('{0:N2} GiB/s' -f ($BytesPerSecond / 1GB)) }
    if ($BytesPerSecond -ge 1MB) { return ('{0:N1} MiB/s' -f ($BytesPerSecond / 1MB)) }
    if ($BytesPerSecond -ge 1KB) { return ('{0:N0} KiB/s' -f ($BytesPerSecond / 1KB)) }
    return ('{0} B/s' -f $BytesPerSecond)
}

while ($true) {
    Clear-Host
    Write-Host 'GTA VI HDD / NVMe cache monitor' -ForegroundColor Cyan
    Write-Host "Updated: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
    Write-Host ''
    Write-Host "Game folder: $GameRoot"
    Write-Host "Hot terrain path: $hotPath"
    Write-Host "Hot terrain target: $hotTarget" -ForegroundColor $(if ($hotTarget -like 'D:\*') { 'Green' } else { 'Yellow' })
    Write-Host "HDD original retained: $(Test-Path -LiteralPath $hddBackup)"
    Write-Host "VODKA cacheDir: $cacheDir"

    foreach ($letter in @('D', 'E')) {
        $disk = Get-CimInstance Win32_PerfFormattedData_PerfDisk_PhysicalDisk -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -match "(^| )${letter}:" } |
            Select-Object -First 1
        $volume = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='${letter}:'" -ErrorAction SilentlyContinue
        if ($disk) {
            Write-Host ('{0}: read {1,-12} write {2,-12} queue {3} | free {4:N1} GB' -f
                $letter, (Format-Rate $disk.DiskReadBytesPerSec), (Format-Rate $disk.DiskWriteBytesPerSec),
                $disk.CurrentDiskQueueLength, $(if ($volume) { $volume.FreeSpace / 1GB } else { 0 }))
        } else {
            Write-Host "${letter}: no disk counter available"
        }
    }

    $work = Get-CimInstance Win32_Process -Filter "Name='vodka.exe' or Name='larp.exe' or Name='game_scarlett_master.exe'" -ErrorAction SilentlyContinue
    if ($work) {
        Write-Host ''
        Write-Host 'Launcher/game process:'
        $work | ForEach-Object {
            Write-Host ("  {0} (PID {1}) {2}" -f $_.Name, $_.ProcessId, $_.CommandLine)
        }
    } else {
        Write-Host ''
        Write-Host 'No VODKA/LARP/game process detected.'
    }

    if (Test-Path -LiteralPath $logPath) {
        $cacheLine = Get-Content -LiteralPath $logPath -Tail 100 -ErrorAction SilentlyContinue |
            Where-Object { $_ -match 'cache_dir\s+D:\\vodka-cache|cache_dir\s+' } |
            Select-Object -Last 1
        if ($cacheLine) { Write-Host "`nLast cache log: $cacheLine" }
    }
    Write-Host "`nPress Ctrl+C to close this monitor. This does not stop VODKA or the game." -ForegroundColor DarkGray
    Start-Sleep -Seconds $RefreshSeconds
}
