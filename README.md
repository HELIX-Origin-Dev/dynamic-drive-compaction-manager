<p align="center">
  <img src=".github/branding/banners/readme-banner-1280x320-dark.png" alt="Dynamic Drive Compaction Manager Banner" width="100%" />
</p>

<p>
  <a href="https://github.com/HELIX-Origin-Dev/dynamic-drive-compaction-manager/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/HELIX-Origin-Dev/dynamic-drive-compaction-manager/ci.yml?branch=main&amp;label=CI&amp;style=plastic&amp;labelColor=090b12" alt="CI" height="22" /></a>
  <a href="https://github.com/HELIX-Origin-Dev/dynamic-drive-compaction-manager/releases"><img src="https://img.shields.io/github/v/release/HELIX-Origin-Dev/dynamic-drive-compaction-manager?display_name=tag&amp;label=Release&amp;style=plastic&amp;labelColor=090b12&amp;color=f43f5e" alt="Release" height="22" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-38bdf8?style=plastic&amp;labelColor=090b12" alt="License: MIT" height="22" /></a>
</p>

# Dynamic Drive Compaction Manager

A measured-benefit **NTFS drive compaction reconciler** for Windows by **HELIX Origin**: a three-pane PowerShell 5.1 & 7+ TUI plus headless CLI that scans a drive or folder, samples each candidate file, and reconciles native NTFS compression state — compressing only what measurably shrinks, decompressing what should never have been compressed. No archives are created, moved, or deleted; compaction is in-place NTFS compression state only.

- **HELIX Origin Portal:** [www.helix-origin.club](https://www.helix-origin.club/)

![Dynamic Drive Compaction Manager TUI — three-pane dashboard](portal/assets/img/tui-preview.png)
## Key Features

- **Safe by default:** a plain run is a DRY RUN simulation — scan, probe, and report with zero mutation. RECONCILE applies every finding automatically once the scan proves the benefit.
- **Measured decisions:** 3x64 KB Deflate sample probe per file; known already-compressed formats (media, archives, fonts, disk images) decompress by rule; compressible trees compress by rule.
- **Fast apply:** in-process `FSCTL_SET_COMPRESSION` (18x+ faster than per-file `compact.exe` in local benchmarks), batched fallback.
- **Resumable scans:** findings cache under `logs\` reuses unchanged files' decisions (exact size + mtime + settings fingerprint) instead of re-sampling whole drives.
- **Opt-in skip profiles:** VCS internals, build output, developer caches, and per-ecosystem folders (Node, Python, .NET, Rust) are pruned from traversal entirely when enabled in `config\app.ini`.
- **On-demand elevation:** elevated only when a probe proves protected items need it — mid-operation elevation runs as a worker process so the live scan/session is never lost. Never silent, never blanket.

## Quick Start

```powershell
# Interactive TUI
.\app.cmd

# Headless dry-run scan of a drive (changes nothing, logs findings)
.\app.ps1 -Drive D

# Scan a folder and emit JSON
.\app.ps1 -Root .\some\folder -Json

# Reconcile: scan (cache-accelerated), then apply every finding
.\app.ps1 -Drive D -Reconcile
```

Configuration lives in `config\app.ini` (settings defaults + opt-in skip profiles under `config\profiles\`); the launcher resolves PowerShell via `config\powershell.ini` (portable PS7 override), then installed PS7, then Windows PowerShell 5.1.

## Tests

```powershell
pwsh -File tests\Run-Tests.ps1            # full suite (PowerShell 5.1 + 7+)
pwsh -File tests\Run-Tests.ps1 -Filter Profiles   # one suite
```

## License

MIT — see [LICENSE](LICENSE).
