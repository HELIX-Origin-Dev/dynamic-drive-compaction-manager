---
title: "Testing & CI"
description: "Numbered modular suites, targeted runs, scratch-tree verification rules, and the lab powershell CI profile."
slug: "developer/testing-and-ci"
category: "Developer"
weight: 3
---

## Suites

Tests live in `tests\` as numbered suites over a shared `_harness.ps1`, driven by `Run-Tests.ps1` (`-Filter` targeted runs, `-ListSuites`):

1. AST parse & PS 5.1 compatibility (first, always)
2. Canonical glyph standard
3. Engine scan decisions (isolated temp trees)
4. Scan & Reconcile flow (stubbed plan/keyboard)
5. Findings cache resume & staleness
6. Opt-in skip profiles (pruning + shipped fragments)
7. Compact apply (real FSCTL on scratch trees, dry-run prediction)
8. Elevation (stubbed `Start-Process`, elevated-worker merge)

```powershell
pwsh -File tests\Run-Tests.ps1                 # full suite
pwsh -File tests\Run-Tests.ps1 -Filter Profiles  # one suite
```

## Verification Rules

- Engine behavior changes require a **monolith-parity check** on a scratch tree (same plan counts/sources) before/after.
- Verification runs on scratch trees only — never reconcile against real user trees unprompted.
- Never trigger UAC from agent/automated contexts; elevation paths are verified via stubs.

## CI

CI is a thin caller into the org test gate (`helix-test-lab` `powershell` profile), which runs the suite under both Windows PowerShell 5.1 and PowerShell 7 plus a headless smoke (`app.ps1 -Root . -Json`).

## Suite Map

| Suite | Covers |
| --- | --- |
| 01 AST/compat | Parse + PS 5.1-only syntax on every script (first, always) |
| 02 Glyphs | Canonical Theme field set + inset invariants |
| 03 Engine | Scan decisions on isolated temp trees, access-probe flags |
| 04 ScanReconcile | Merged flow, DRY RUN simulation, elevation accept/decline (stubbed) |
| 05 FindingsCache | Resume, staleness, corrupt/foreign cache handling |
| 06 Profiles | Ini parsing, skip-profile merge, pruning, shipped fragments |
| 07 CompactApply | Real FSCTL apply + dry-run prediction on scratch trees |
| 08 Elevation | Admin check, relaunch capture, hidden worker, resident broker (stubbed) |
