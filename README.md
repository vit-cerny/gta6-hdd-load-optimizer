# GTA VI HDD Load Optimizer

A small, reversible Windows helper for keeping the full game on an HDD while
placing selected, frequently-read folders on an SSD/NVMe hot cache.

See [RESEARCH.md](RESEARCH.md) for the current tool/port survey and why this
project does not attempt a whole-game asset or polygon rewrite.

## What it does

- Copies a folder to an SSD using restartable `robocopy /Z`, with two copy
  threads by default to avoid hammering an external HDD.
- Checks relative file names and sizes before switching the game path.
- Keeps the original HDD folder as `<folder>.hdd-original`.
- Uses a directory junction so the game can keep opening the original path.
- Can switch back to the HDD copy while keeping the SSD copy for later, or
  explicitly delete the inactive SSD copy.

Run the isolated, test-only smoke check with `.\Test-HddOptimizer.ps1`. It
creates a temporary fake game folder, uses the built-in Windows `whoami.exe` as
a harmless launcher, verifies SSD/HDD switching, junction safety, the profile,
and OptiSIX cache-plan behavior (including stale same-size files and parked
HDD originals), then cleans up. The smoke check needs a second fixed volume for
its cross-volume guard test.

This is a **byte-identical hot-folder cache**, not an automatic cache and not an
asset compressor. It does not downscale textures, reduce polygons, or modify
game archives. There is no validated public tool that safely preprocesses every
GTA VI texture and model while preserving playability.

## Requirements

- Windows 10/11 and PowerShell 5.1 or later.
- A game folder on one drive and, for SSD mode, an SSD/NVMe cache folder on
  another.
- Enough SSD space for the selected folder in SSD mode. The copy step checks
  free space plus 1 GiB of headroom before copying.
- Close the game and VODKA before switching cache modes.

## Use

Open PowerShell in this repository. Example (replace paths with your own):

```powershell
.\Manage-HddHotCache.ps1 `
  -GameRoot 'E:\Games\GTA VI\Game' `
  -RelativePath 'data\ttdb\terrain' `
  -CacheRoot 'D:\GTA6-HotCache'
```

For a live view of the hot-folder junction, VODKA cache path, and D:/E: disk
activity, run `Monitor-HddCache.cmd`. Press Ctrl+C to close the monitor; it
does not stop the launcher or game.

## Choose a quality profile before launch

`Set-HddQualityProfile.ps1` changes OptiSIX's runtime mip/LOD settings, not the
game's asset files. It makes a timestamped backup first and can optionally
start any launcher that already points at the same game folder:

```powershell
.\Set-HddQualityProfile.ps1 -GameRoot 'E:\Games\GTA VI\Game' -Profile Menu
```

Or apply a profile and open VODKA:

```powershell
.\Set-HddQualityProfile.ps1 -GameRoot 'E:\Games\GTA VI\Game' -Profile Subtle -LauncherPath 'E:\Path\To\vodka-launcher.exe'
```

To run cache-check + profile selection **before** starting a launcher, use the
wrapper instead of the launcher's ordinary shortcut. `VisualSafe` is the
default: it keeps subtle texture/LOD reductions, restores main/contact shadows
for scene contrast, and leaves bloom/exposure and the other visual toggles
unchanged. It will reuse an already-open launcher,
but refuses to edit settings while VODKA/game or shader preparation is active.

```powershell
.\Launch-HddOptimized.ps1 -GameRoot 'E:\Games\GTA VI\Game' -CacheRoot 'D:\GTA6-HotCache' -LauncherPath 'E:\Path\To\vodka-launcher.exe'
```

`-LauncherPath` can point to VODKA or another launcher executable already
configured for the same `GameRoot`; this wrapper starts or reuses the launcher
but does not hook its Play button.

By default `-HotCacheMode Ssd` enables or reuses the selected SSD hot-folder
cache. Use `-HotCacheMode Hdd` for an HDD-only launch: the wrapper restores the
original HDD terrain folder if a junction is active and switches any relocated
OptiSIX cache files back to their retained `.hdd-original` HDD copies, keeping
inactive SSD copies untouched for later. Windows asks for administrator
approval if file links must be removed to restore the OptiSIX cache files.
`-MoveOptiSIXCache` cannot be combined with `-HotCacheMode Hdd`; use SSD mode
for that optional one-time relocation. The `.cmd` wrapper takes
`[profile] [Ssd|Hdd] [MoveOptiSIXCache]` (the profile may be omitted and the
last two options may be swapped), for example:

```bat
Launch-HddOptimized.cmd "E:\Games\GTA VI\Game" "D:\GTA6-HotCache" "E:\Path\To\vodka-launcher.exe" VisualSafe Hdd
```

For an optional one-time move of OptiSIX's read cache onto the SSD in SSD mode,
add `-MoveOptiSIXCache` to the PowerShell command (or pass `MoveOptiSIXCache` to
the `.cmd` wrapper, even without an explicit profile). It copies only
`optisix_cache.bin`, `optisix_cache.idx`, and `optisix_disk.txt` with one copy
thread, then creates file links at their original paths. Windows asks for
administrator approval because file links require it on some systems. The
original HDD files are retained as `.hdd-original`; saves and game archives are
not changed. The HDD cache originals are a snapshot from before the move, while
OptiSIX updates the SSD copy during later runs.

To switch back to that retained HDD snapshot directly (the SSD copy is left in
place), run PowerShell as Administrator:

```powershell
.\Manage-OptiSIXDiskCache.ps1 -GameRoot 'E:\Games\GTA VI\Game' -CacheRoot 'D:\GTA6-HotCache\optisix-cache' -Action Restore
```

Preview either action without changing anything by adding `-PlanOnly`.
`-Action Enable` copies only new or changed cache files (size or timestamp
difference, with a 2-second filesystem tolerance) and creates the links; if the
links are already active it makes no changes. Re-enabling after playing on a
restored HDD snapshot therefore refreshes stale same-size files instead of
linking to old SSD data. If an interrupted link operation left a live cache
path missing while `.hdd-original` is present, `-PlanOnly` reports it as
`Parked` and the next `Enable` or `Restore` recovers the file.

Run this setup before the next game launch. The selected cache mode and OptiSIX
settings persist, and VODKA's save data is not changed. Later launches can use
the ordinary VODKA shortcut; to switch between SSD hot-cache and HDD-only mode,
or to change profiles again, rerun the wrapper. This does not hook into a
launcher's Play button.

`VisualSafe` is recommended first after a visual/rendering problem. `Subtle`
keeps all existing visual toggles unchanged. `Balanced` and `HddMax` use OptiSIX
`TextureReduction=2`, which forces coarser textures nearby and may affect some
missions or the wardrobe. `Restore` restores the newest OptiSIX backup.

The tool does not promise HDD performance equal to SSD. Texture/LOD controls
can reduce some runtime work, but they do not shrink archived textures or
polygons. The selected terrain folder is a byte-identical SSD copy; the HDD
original and save files remain in place.

Actions:

```powershell
# Copy/resume, verify, then use the SSD cache. Keeps the HDD original.
.\Manage-HddHotCache.ps1 -GameRoot 'E:\Games\GTA VI\Game' -RelativePath 'data\ttdb\terrain' -CacheRoot 'D:\GTA6-HotCache' -Action Enable

# Optionally start a launcher after the cache is enabled. Works with VODKA or another launcher
# that already points at the same GameRoot; no launcher-specific mod or patch is needed.
.\Manage-HddHotCache.ps1 -GameRoot 'E:\Games\GTA VI\Game' -RelativePath 'data\ttdb\terrain' -CacheRoot 'D:\GTA6-HotCache' -Action Enable -LauncherPath 'E:\Path\To\vodka-launcher.exe'

# Restore the HDD folder and keep the SSD copy for later.
.\Manage-HddHotCache.ps1 -GameRoot 'E:\Games\GTA VI\Game' -RelativePath 'data\ttdb\terrain' -CacheRoot 'D:\GTA6-HotCache' -Action Disable

# Restore the HDD folder, then ask for an explicit confirmation before deleting the inactive SSD copy.
.\Manage-HddHotCache.ps1 -GameRoot 'E:\Games\GTA VI\Game' -RelativePath 'data\ttdb\terrain' -CacheRoot 'D:\GTA6-HotCache' -Action RemoveCache
```

If a copy is interrupted, run the same `Enable` command again. Robocopy resumes
partial files and logs to `hdd-cache-copy.log` under the cache root. Do not
delete the `.hdd-original` folder unless you have verified the game and have
another backup.

## Choosing folders

Start with one folder at a time and compare load/stutter behavior. A large
texture-store folder can be a reasonable candidate, but which data is hottest
depends on the game and the scenes played. Avoid copying the whole game unless
the SSD has ample free space.

## Safety and scope

- No game files are included in this repository.
- The tool only copies folders the user explicitly names.
- `CacheRoot` must be a dedicated local folder outside `GameRoot`. Before
  switching, SSD mode verifies the junction target and checks free space; it
  refuses to adopt or replace an existing junction that points somewhere else.
- The two-thread limit only applies during the initial folder copy; it does not
  throttle normal game reads. It cannot prevent an HDD/USB cable/power failure.
- If an external drive disconnects or Windows logs Disk events 51, 129, 153, or
  157, stop bulk copies, save/exit the game normally, and back up important data
  before further testing. A cache script is not a drive-health repair.
- Launching is optional and generic: the SSD junction is transparent to VODKA and other launchers that use the same game folder.
- It does not bypass DRM, signatures, or anti-tamper.
- It does not bundle VODKA, OptiSIX, game assets, keys, or third-party binaries.
- Keep adequate free space on the SSD for Windows and the game's own caches.

## License

MIT. See [LICENSE](LICENSE).
