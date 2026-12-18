---
title: "Safety & Compaction"
description: "Scan-by-default, DRY RUN simulation, measured-benefit decisions, findings-cache staleness, skip-profile pruning, and on-demand elevation."
slug: "user/safety-and-compaction"
category: "User"
weight: 4
---

## Safe by Default

- **Scan by default changes nothing.** A plain run simulates the apply and reports; only RECONCILE mutates, and only NTFS compression state — no archive files are created, moved, or deleted.
- **DRY RUN is a real simulation.** Every planned item gets an existence + writable-handle probe; predicted failures are listed before RECONCILE ever runs.
- **Measured benefit only.** A file compresses when its 3x64 KB Deflate sample ratio beats the threshold, unless an override list decides first. Already-compressed formats (JPEG/PNG, MP3/MP4, ZIP/7z, fonts, PDF, disk images such as `.vhdx`/`.vmdk`/`.iso`) decompress by rule.
- **Reparse-safe:** junction/symlink directories are listed but never descended during scans.

## Findings Cache

Decisions persist to `logs\findings-<drive>-<root-hash>.json` (atomic write). A cached decision is reused only when the file's **exact size and mtime** still match; the whole cache invalidates on root, schema, or settings-fingerprint mismatch. Pass `-NoResume` to force a full scan.

## Skip Profiles

Opt-in profiles in `config\profiles\*.ini` (enabled via `[profiles] enabled` in `config\app.ini`) contribute folder-name fragments merged into the traversal skip list. Skipped directories are **pruned** — never descended into — so scans of trees full of `node_modules`, Rust `target`, or Python venvs stay fast. Shipped profiles: `vcs`, `build-output`, `caches`, `node`, `python`, `dotnet`, `rust`.

## Elevation

Strictly on demand: probe first, prompt only when the specific action needs it.

- Dashboard `[E]` manually relaunches elevated (stateless surface).
- Mid-operation elevation runs as an **elevated worker** (plan/result temp files); the parent session waits and merges the result — scan state is never lost.
- Declining proceeds unelevated with failures recorded. DDCM never elevates silently and never modifies UAC policy/registry state; it remains a native PowerShell script, never a system service.

## How an Apply Flows

```mermaid
flowchart LR
    Scan["Scan + decide<br/>(probe flags access)"] --> Plan["Plan items"]
    Plan --> Check{"NeedsElevation<br/>flags any?"}
    Check -- "No" --> Apply["FSCTL apply in-process"]
    Check -- "Yes, declined" --> Apply
    Check -- "Yes, accepted" --> Worker["Hidden elevated worker<br/>(broker or one-shot)"]
    Worker --> Merge["Result merges into<br/>live session"]
    Apply --> Merge
```

The elevation prompt appears **only** when flagged items exist — user-owned trees reconcile with no UAC at all. Declining is safe: the apply proceeds unelevated and access failures land in the result's failed list.

## When FSCTL Is Unavailable

If the in-process FSCTL type cannot load (for example under Constrained Language Mode), the apply falls back to batched `compact.exe` chunks (100 items per spawn) with per-item retry so failures stay attributable. The scan probe falls back to a managed writable-handle open the same way.
