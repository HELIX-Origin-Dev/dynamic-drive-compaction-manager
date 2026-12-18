---
title: "TUI Guide"
description: "Dashboard, Drive Status, Settings, and the merged Scan & Reconcile flow with DRY RUN and RECONCILE modes."
slug: "user/tui-guide"
category: "User"
weight: 2
---

The TUI uses the standard three-pane design: framed title bar (with `PS x.y | MODE | ADMIN|STANDARD`), an aligned actions/list pane beside **DETAILS & STATUS**, a wide **CONSOLE** pane streaming the tool's own log lines, and a framed hint bar. Frames draw once per view; navigation rewrites only changed interior rows.

## Views

- **Dashboard** — drive overview and navigation. `[E] Elevate Admin` appears only while standard.
- **Drive Status** — per-drive rows from `Get-DriveRows`.
- **Settings** — Mode (`DRY RUN` | `RECONCILE`), size floor, ratio threshold, keep-dirs, skip profiles.
- **Scan & Reconcile** — the single merged flow (below).

## Scan & Reconcile

One run scans (findings-cache accelerated), then:

- **DRY RUN:** simulates the entire apply — per-item existence + writable-handle probe — lists predicted failures in the console, and reports `N change(s) would be applied. No changes made.`
- **RECONCILE:** applies every finding automatically via in-process `FSCTL_SET_COMPRESSION`. No picking, no per-item prompts: the decision engine already filtered by measured benefit.

Progress streams to the CONSOLE pane with coalesced redraws (at most one per 100 ms); DETAILS shows structured `CURRENT` fields (items scanned/applied, elapsed) while file paths stream to the console log only.

## Elevation, on demand

Runs probe the plan first. Elevation is requested only when existing items actually fail the access probe:

- **Accepted:** the privileged step runs as an elevated worker process; the parent waits, merges the result, and the scan/TUI session continues in place — never a relaunch-and-rescan.
- **Declined:** execution continues unelevated and failures are recorded in the result.
