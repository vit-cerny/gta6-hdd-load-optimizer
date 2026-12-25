# Research snapshot

Checked 2026-12-25 against public project documentation and GitHub notices.
This is a focused review, not a claim that every repository on the internet was
audited. No game assets were downloaded or included.

## PC recompile and launcher status

- The public VODKA upstream at
  [skuza-oss/vodka](https://github.com/skuza-oss/vodka) was unavailable after
  GitHub processed Take-Two's
  [2026-12-22 DMCA notice](https://github.com/github/dmca/blob/master/2026/12/2026-12-22-take-two.md).
  The notice says GitHub processed it across a 2,441-repository network. This
  optimizer does not include VODKA, game executables, or assets. Avoid
  unverified mirrors and forks when looking for replacement binaries.
- Public tool documentation lists VIctory, LARP-based launchers, Darner, and
  VODKA as compatibility/mod-loader targets. Those are launcher/compatibility
  variants, not evidence of a separate native PC build or a storage optimizer.
  VI:MP is a multiplayer project, not an HDD asset-loading solution.
- The launch wrapper in this repository is launcher-agnostic: it runs a
  pre-launch cache/profile check, then opens or reuses a launcher executable
  already configured for the same game folder. It is not a VODKA plugin and
  does not hook a launcher's Play button.

## Asset tools and limits

- [vicerpf](https://github.com/0x000NULL/vicerpf) documents RPF9 support for
  Xbox Series build 1.0.2.1 and manual extraction, conversion, mod packaging,
  and texture replacement. Its README says replacement PNGs must retain the
  original dimensions and imported GLB models must retain the same triangle
  count. That is not an automatic texture downscaler or polygon reducer.
- [OpenRAGE](https://github.com/Two-Play/openrage) documents GTA VI archive,
  texture, and model editing as preview support. Its README says no GTA VI file
  it writes has been tried in-game, and its current mod loader does not serve
  streamed models or textures. It is therefore not a validated whole-game
  optimization path for this setup.
- These tools can be useful for careful, reversible modding experiments, but
  their documentation does not establish a safe batch process that shrinks all
  GTA VI textures/models and preserves missions, collisions, streaming, and
  compatibility. This repository deliberately does not automate that.

## What this optimizer can do

- The selected terrain folder is copied byte-for-byte to SSD and exposed through
  a junction; the HDD original remains. The full game stays on HDD.
- OptiSIX mip/LOD settings can reduce detail at runtime. They do not rewrite or
  compress the archives and do not make uncached HDD reads as fast as SSD reads.
- Shader/pipeline and disk caches help repeated work after they are populated;
  the initial scan/cache fill still reads source files from the HDD.
- The two-thread limit only affects the initial hot-folder copy. If the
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
