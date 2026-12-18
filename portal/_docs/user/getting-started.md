---
title: "Getting Started"
description: "Operating System: Windows 10 or 11 with an NTFS volume. Shell: Windows PowerShell 5.1 or PowerShell 7+."
slug: "user/getting-started"
category: "User"
weight: 1
---

## Requirements

- **Operating System:** Windows 10 or Windows 11 with an **NTFS** volume (compaction is native NTFS compression state).
- **Shell:** Windows PowerShell **5.1** (built into Windows) or **PowerShell 7+**. The `app.cmd` launcher resolves a portable PS7 from `config\powershell.ini` first, then installed PowerShell 7, then 5.1.
- **Privileges:** Standard user works for user-owned trees. Protected locations (other users' profiles, parts of `C:\Windows`) need elevation, which DDCM requests on demand only (see [Safety & Compaction](/user/safety-and-compaction/)).

## Launching

### Option 1: Double-Click Launcher

Run `app.cmd` from File Explorer or `cmd.exe` — no arguments launches the interactive TUI.

### Option 2: PowerShell Terminal

```powershell
.\app.ps1
```

The title bar shows your privilege level (`ADMIN` or `STANDARD`). On the dashboard, `[E] Elevate Admin` relaunches elevated when you choose it — elevation is never automatic at startup.

## First Scan (changes nothing)

A plain run is a **DRY RUN**: scan, sample, simulate, report. Try it headlessly:

```powershell
.\app.ps1 -Drive D
```

You get the planned compress/decompress counts, decision sources, and predicted failures. Nothing on disk changes.

## Data Locations

| Purpose | Path |
| --- | --- |
| Configuration (`app.ini`, profiles, launcher override) | Project-root `config\` |
| Findings cache + retained logs | Project-root `logs\` |

## Your First DRY RUN, Step by Step

1. Launch `app.cmd` (or `app.ps1`) and open **Scan & Reconcile**, or run headlessly: `app.ps1 -Drive D`.
2. DDCM walks the tree (pruning skipped folders), samples candidate files, and decides per file.
3. In **DRY RUN** (the default mode) it then simulates the full apply: every planned item gets an existence + writable-handle probe, predicted failures are listed, and the summary reports what *would* change. Nothing on disk is modified.

Typical headless output:

```text
Files to COMPRESS:   3 files, 0.00 GB
Files to DECOMPRESS: 0 files, 0.00 GB
Folders to compress: 1; folders to decompress: 0
Decision sources (all scanned files):
  known-path: 1
  scan: 1

DRY RUN: 3 change(s) would be applied; 0 would fail. No changes made.
```

## What the Numbers Mean

| Line | Meaning |
| --- | --- |
| `Files to COMPRESS` | Files whose measured ratio (or rule) says compress and are not yet compressed |
| `Decision sources` | `scan` = measured this run, `known-path`/`known-ext` = rule decided, `below-floor` = under the size floor |
| `would fail` | Items the dry-run probe predicts FSCTL would reject (usually access) — listed individually |
