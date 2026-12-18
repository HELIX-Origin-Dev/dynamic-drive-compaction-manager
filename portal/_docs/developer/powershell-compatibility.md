---
title: "PowerShell Compatibility"
description: "PowerShell 5.1 + 7+ syntax constraints, UTF-8 BOM rules, and the canonical glyph trio."
slug: "developer/powershell-compatibility"
category: "Developer"
weight: 2
---

DDCM targets **Windows PowerShell 5.1 and PowerShell 7+** with zero dependencies.

- **Syntax:** PS 5.1-compatible only — no `&&` / `||` operators, no `??` / `??=`, no ternary. Suite 01 AST-parses every script and token-checks for PS7-only operators on both shells.
- **Encoding:** every script containing non-ASCII bytes carries a UTF-8 BOM.
- **Glyphs:** the canonical trio Theme sets (UTF-8 rounded, OEM block elements, ASCII fallback) with the full field set string-typed, selected by terminal capability detection — never hardcoded.
- **Native commands:** `$PSNativeCommandUseErrorActionPreference` is disabled under `Stop` so child stderr progress never terminates a lane; exit codes are read explicitly.
- **Elevation:** `Start-Process -Verb RunAs` via the current process exe (portable-PS7 choice survives elevation). Tests stub `Start-Process` — UAC is never triggered from automated contexts.

## 5.1 Quirks Encountered (and Fixed)

- **`ConvertFrom-Json` arrays do not enumerate through the pipeline on 5.1** — `@($json | ConvertFrom-Json)` yields one `Object[]` blob. Assign first, then wrap: `$raw = ... | ConvertFrom-Json; $items = @($raw)`.
- **Non-ASCII without BOM misreads on 5.1** — every script with non-ASCII bytes carries a UTF-8 BOM (the org global gate enforces it).
- **CRLF breaks naive line parsers** — workflow YAML and label files are LF in the repo; a CRLF `labels.yml` silently produced zero parsed labels in the sync script.
- **Missing parameter-list commas are parse errors the targeted suites missed** — suite 01 AST-parses the entry script too, which is how the latent one was caught.
