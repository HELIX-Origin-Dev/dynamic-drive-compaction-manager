---
title: "CLI Reference"
description: "Headless parameters: -Drive, -Root, -Reconcile, -Json, findings cache, keep rules, and override lists."
slug: "user/cli-reference"
category: "User"
weight: 3
---

Headless mode mirrors the TUI modes exactly. Passing `-Drive`, `-Root` (explicit), `-Reconcile`, or `-Json` selects CLI mode.

## Core Parameters

| Parameter | Meaning |
| --- | --- |
| `-Drive <letter>` | Target a whole drive (e.g. `-Drive D`). |
| `-Root <path>` | Target a folder tree (default `D:\`). |
| `-Reconcile` | RECONCILE mode: scan, then apply every finding. Without it, a plain run is a DRY RUN simulation (zero mutation). |
| `-Json` | Emit the scan result as JSON (root, mode, scanned/cached counts, compress/decompress totals, plan). |
| `-FindingsFile <path>` | Findings-cache file for resumable scans. |
| `-NoResume` | Ignore the findings cache; force a full scan. |

## Decision Parameters

| Parameter | Default | Meaning |
| --- | --- | --- |
| `-KeepMinMB` | `1.0` | Files below this size are decompress/no-op by floor rule. |
| `-MaxRatio` | `0.85` | Compress only if the sample ratio is at or below this. |
| `-KeepDirs` | `node_modules` | Folder names whose trees always compress (folder rule). |
| `-AlwaysCompressPaths` | `*\node_modules\*` | Path globs that always compress. |
| `-AlwaysDecompressPaths` | *(none)* | Path globs that always decompress. |
| `-AlwaysDecompressExt` | media/archives/fonts/images list | Extensions that always decompress (already-compressed formats, disk images). |
| `-ConfigFile <path>` | `config\app.ini` | Override the config location. |

Explicit CLI values beat `config\app.ini` `[settings]` defaults, which beat entry defaults.

## Examples

```powershell
# Dry-run scan of drive D (changes nothing)
.\app.ps1 -Drive D

# Folder scan as JSON with cache resume
.\app.ps1 -Root .\some\folder -Json

# Reconcile a tree with a stricter ratio
.\app.ps1 -Root .\some\folder -Reconcile -MaxRatio 0.90
```

Exit code is `0` on success, `2` when CLI usage is invalid or elevation was cancelled/failed in the worker path.

## More Examples

```powershell
# Whole-drive JSON scan (DRY RUN, changes nothing)
.\app.ps1 -Drive D -Json

# Folder scan with a resumable findings cache at a known path
.\app.ps1 -Root D:\Projects -FindingsFile .\logs\findings.json

# Force a full resample, ignoring the cache
.\app.ps1 -Root D:\Projects -NoResume

# Custom keep-trees (compress zones) on the command line
.\app.ps1 -Root D:\Projects -KeepDirs node_modules, vendor

# Reconcile a tree unattended (probe-flagged items elevate via worker)
.\app.ps1 -Root D:\Projects -Reconcile
```

## Exit Codes

| Code | Meaning |
| --- | --- |
| `0` | Success (scan complete; reconcile applied what it could) |
| `2` | Usage error, or elevation cancelled/failed in the worker path |

## Precedence

Explicit CLI values beat `config\app.ini` `[settings]` defaults, which beat entry defaults. The findings cache fingerprint covers the effective settings, so changing any of them invalidates stale decisions automatically.
