---
title: "Architecture"
description: "Entry script, Core modules (config/engine/elevation), UI modules (frame/tui), findings cache, and the FSCTL apply path."
slug: "developer/architecture"
category: "Developer"
weight: 1
---

## Layout

| Path | Role |
| --- | --- |
| `app.ps1` / `app.cmd` | Generic entry + launcher (portable-PS7 override -> installed PS7 -> 5.1). CLI modes, TUI launch, elevated-worker mode. |
| `src\Core\config.ps1` | Settings seed, ini parsing (UTF-8), opt-in skip-profile loading merged into `$SkipTop`. |
| `src\Core\engine.ps1` | Decision engine (verbatim monolith logic): sample probe, file decisions, DFS scan with `$SkipTop` pruning, findings cache, FSCTL `Invoke-CompactPlan` (with `-DryRun` simulation). |
| `src\Core\elevation.ps1` | `Test-IsAdministrator`, current-exe elevated relaunch, `Invoke-ElevatedCompact` worker (plan/result temp JSON, waited + merged). |
| `src\UI\frame.ps1` | Three-pane primitives: canonical glyph trio, layout, framed boxes/title/bottom bars, content-diff updates, denoise/progress helpers. |
| `src\UI\tui.ps1` | Views: dashboard, drive status, settings, merged Scan & Reconcile (DRY RUN simulation branch, on-demand elevation prompt). |
| `config\` | `app.ini` (profiles + settings defaults), `powershell.ini`, `profiles\*.ini`. |
| `logs\` | Findings cache + retained raw logs (gitignored). |
| `tests\` | Numbered suites (01 AST/compat first) + harness + runner. |

## Apply Path

Primary: in-process `FSCTL_SET_COMPRESSION` (0x9C040) with a `GENERIC_READ|GENERIC_WRITE` handle — 18x+ faster than per-file `compact.exe` in local benchmarks (400 files). Fallback when the type cannot load (e.g. constrained language mode): batched `compact.exe` chunks with per-item retry for attribution.

## Scan Walk

Manual DFS stack walk: `$SkipTop`-matched directories are pruned (never descended), reparse containers are listed but not descended (matching `Get-ChildItem -Recurse` semantics, parity-proven), and progress callbacks coalesce to at most one redraw per 100 ms in the TUI.

## Pipeline at a Glance

```mermaid
flowchart TD
    Walk["DFS walk with<br/>$SkipTop pruning"] --> Decide["Per-file decision<br/>(rules, then Deflate sample)"]
    Decide --> Cache["Findings cache<br/>(size+mtime+fingerprint)"]
    Cache --> Plan["Plan items<br/>(+ NeedsElevation flags)"]
    Plan --> Apply["Invoke-CompactPlan<br/>(FSCTL or compact.exe)"]
    Apply --> Report["Applied/Failed counts<br/>+ would-fail list (dry run)"]
```

## Findings Cache Format

One JSON file per `(drive, root)` under `logs\`, written atomically (temp + move):

```json
{
  "schema": 1,
  "root": "d:\\",
  "fingerprint": "<settings hash>",
  "createdUtc": "2026-12-18T03:13:55Z",
  "entries": {
    "d:\\projects\\notes.txt": { "size": 195000, "mtime": 639331572291874736, "action": "compress", "source": "scan", "ratio": 0.31 }
  }
}
```

A cached decision is reused only on exact size + mtime match; folder decisions and access flags are always read live.
