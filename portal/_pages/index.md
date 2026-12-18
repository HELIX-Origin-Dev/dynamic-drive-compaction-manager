---
title: "Dynamic Drive Compaction Manager Documentation"
description: "User and developer documentation for Dynamic Drive Compaction Manager — measured-benefit NTFS compaction reconciler with a three-pane PowerShell TUI and headless CLI."
permalink: /
layout: docs
book: docs
modal: false
hero:
  eyebrow: HELIX Origin • Documentation
  title: "Dynamic Drive Compaction Manager"
  lead: "Dynamic Drive Compaction Manager (DDCM) is a measured-benefit NTFS compaction reconciler built by HELIX Origin: it scans a drive, samples each file, and reconciles native compression state — compressing only what measurably shrinks."
  actions:
    - label: "Getting Started"
      url: /user/getting-started/
      style: primary
    - label: GitHub Repository
      url: https://github.com/HELIX-Origin-Dev/dynamic-drive-compaction-manager
---

**Dynamic Drive Compaction Manager (DDCM)** is a **PowerShell 5.1 & 7+ TUI and CLI** built by **HELIX Origin** for reconciling native **NTFS compression state** on Windows drives. It samples candidate files, compresses only files whose measured ratio beats the threshold, and decompresses formats that should never be compressed — with a full DRY RUN simulation before anything changes.

```mermaid
flowchart LR
    Scan["Scan drive or folder"] --> Decide["Decide per file<br/>(sample probe + rules)"]
    Decide --> Dry["DRY RUN<br/>(simulate apply, zero mutation)"]
    Decide --> Apply["RECONCILE<br/>(FSCTL apply, in place)"]
    Scan -. cache resume .-> Decide
```

> [!TIP]
> The simulation is the point: DRY RUN runs the whole apply against a writable-handle probe and lists predicted failures before a single byte changes.

![Dynamic Drive Compaction Manager TUI — three-pane dashboard](/assets/img/tui-preview.png)
## How Decisions Are Made

| Source | Rule |
| --- | --- |
| Known already-compressed formats (media, archives, fonts, disk images) | Decompress by rule |
| Compressible trees (e.g. `node_modules`) | Compress by rule |
| Everything else above the size floor | Compress only if the Deflate sample ratio beats the threshold |

## Where to Start

- **New users:** Read [Getting Started](/user/getting-started/) and [Safety & Compaction](/user/safety-and-compaction/).
- **Daily workflows:** Explore [TUI Guide](/user/tui/) and [CLI Reference](/user/cli-reference/).
- **Contributors:** See [Architecture](/developer/architecture/) and [Testing & CI](/developer/testing-and-ci/).
