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
