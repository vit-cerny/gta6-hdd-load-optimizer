# Research snapshot

Checked 2026-12-27 against public project documentation, the community
[awesome-gta6-reverse-engineering](https://github.com/Ahmet-Dedeler/awesome-gta6-reverse-engineering)
index, and GitHub notices. This is a focused review, not a claim that every
repository on the internet was audited. No game assets were downloaded or
included.

## PC recompile and launcher status

- The public VODKA upstream at
  [skuza-oss/vodka](https://github.com/skuza-oss/vodka) was unavailable after
  GitHub processed Take-Two's
  [2026-12-22 DMCA notice](https://github.com/github/dmca/blob/master/2026/12/2026-12-22-take-two.md).
  The notice says GitHub processed it across a 2,441-repository network. This
  optimizer does not include VODKA, game executables, or assets. Avoid
  unverified mirrors and forks when looking for replacement binaries.
- The community index lists console translation layers, Windows/Linux/macOS
  recompilation forks, launchers, archive explorers, and mod loaders. VIctory,
  larp-based runtimes, Darner, and VODKA are launcher/compatibility targets, not
  separate native PC builds or HDD storage optimizers. Several forks expose
  texture-memory budgets for small-VRAM cards, but those are runtime memory
  limits, not documented HDD throughput or archive-size reductions.
- The launch wrapper in this repository is launcher-agnostic: it runs a
  pre-launch cache/profile check, then opens or reuses a launcher executable
  already configured for the same game folder. It is not a VODKA plugin and
  does not hook a launcher's Play button.

## Asset tools and limits

- [vicerpf](https://github.com/0x000NULL/vicerpf) documents RPF9 extraction,
  conversion, manual texture replacement, and repacking. Its README says
  replacement PNGs must keep the same dimensions and imported glTF models must
  keep the same triangle count. Its companion
  [vicerpf-modloader](https://github.com/0x000NULL/vicerpf-modloader) reports
  rebuilt archives and loose files being read in-game under VODKA, larp, and
  other PC runtimes. That makes careful manual same-size modding more credible,
  but it is still not an automatic texture downscaler or polygon reducer.
- [forge9](https://github.com/nineforge0/forge9) documents archive extraction,
  in-place replacement, repacking with table-of-contents re-encryption, and
  byte-identical round trips. The community index notes that its repacked
  archives have not been shown loading in the game; its documentation does not
  establish a validated whole-game modified-asset path.
- [OpenRAGE](https://github.com/Two-Play/openrage) and the wider
  RAGE-9 explorer/editor list support previews, extraction, and selective
  editing. They do not document a safe batch process that shrinks every GTA VI
  texture and model while preserving missions, collisions, streaming, and
  compatibility. This repository deliberately does not automate that.

## What this optimizer can do

- The selected terrain folder is copied byte-for-byte to SSD and exposed through
  a junction; the HDD original remains. HDD-only mode switches back to the
  retained HDD folder, keeping the inactive SSD copy for later. The full game
  stays on HDD.
- OptiSIX runtime mip/LOD settings can reduce detail at load/render time. They
  do not rewrite or compress the archives and do not make uncached HDD reads as
  fast as SSD reads.
- OptiSIX's own read cache (`optisix_cache.bin`, `optisix_cache.idx`,
  `optisix_disk.txt`) can optionally be copied to SSD with one-thread Robocopy
  and linked at its original paths. The original HDD cache files are retained
  as `.hdd-original`, and Restore switches back without deleting the SSD copy.
  This relocates a byte-identical cache; it is not an asset optimizer.
- Shader/pipeline and disk caches help repeated work after they are populated;
  the initial scan/cache fill still reads source files from the HDD.
- The two-thread copy limit only affects the initial hot-folder copy. If the
  junction is already active, the wrapper skips that copy. Neither setting
  repairs an unreliable drive or prevents USB disconnects.

## Storage warning

For Windows Disk Event 51, see
[Microsoft's explanation](https://learn.microsoft.com/en-us/troubleshoot/windows-server/backup-and-storage/event-id-51-information).
It describes an I/O error during a paging operation and notes that the event's
displayed disk number may not always identify the exact device. Treat repeated
errors or surprise removals as a storage-path/drive warning: save and exit,
back up important data, and check the drive, cable, port, and power before
running bulk copies or stress tests.
