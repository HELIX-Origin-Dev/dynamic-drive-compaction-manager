---
title: "The TUI"
description: "Dashboard, Drive Status, Settings, and the merged Scan & Reconcile flow with DRY RUN and RECONCILE modes."
slug: "user/tui"
category: "User"
weight: 2
---

The TUI uses the standard three-pane design: framed title bar (with `PS x.y | MODE | ADMIN|STANDARD`), an aligned actions/list pane beside **DETAILS & STATUS**, a wide **CONSOLE** pane streaming the tool's own log lines, and a framed hint bar. Frames draw once per view; navigation rewrites only changed interior rows.

![Dynamic Drive Compaction Manager TUI — three-pane dashboard](/assets/img/tui-preview.png)

## Layout

![Dynamic Drive Compaction Manager TUI — three-pane dashboard](/assets/img/tui-preview.png)

- **Title bar:** a full-width rounded bar with `DDCM` (left) and `PS x.y | MODE | ADMIN|WORKER|STANDARD` on the right.
- **ACTIONS pane:** the dashboard menu (Scan & Reconcile, Drive Status, Settings) — actions only, short titles; the selected action's full description appears in DETAILS & STATUS. List views page by viewport rows (`Left`/`Right` jump one page).
- **DETAILS & STATUS:** mode, size floor, ratio threshold, drive count, elevation state, and structured `CURRENT` fields during runs.
- **CONSOLE pane:** the tool's own log lines plus the current item, tail-following; raw per-file paths stream here, never into DETAILS.
- **Hint bar:** a framed bar with segmented `[Key] Label` hints.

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

## View Flow

```mermaid
flowchart TD
    Dash["Dashboard"] --> Scan["Scan & Reconcile"]
    Dash --> Drives["Drive Status"]
    Dash --> Settings["Settings"]
    Scan --> Probe{"Access flags<br/>from scan"}
    Probe -- "none (or ADMIN)" --> Apply["RECONCILE apply in-frame"]
    Probe -- "flagged items" --> Ask["Prompt: elevate?"]
    Ask -- "Yes" --> Worker["Hidden elevated worker<br/>(progress piped back)"]
    Ask -- "No" --> Apply
    Worker --> Apply
    Apply --> Done["Result in DETAILS + CONSOLE tail"]
```

## Reading Progress

- The DETAILS pane shows structured `CURRENT` fields during long runs (`Items: x / y`, `Scanned:`, `Elapsed:`) — never a stream of file paths.
- The CONSOLE pane streams the tool's own log lines plus the current item path, so the details stay readable while the log stays complete.
- Redraws coalesce to at most one per 100 ms (the final 100% frame always draws), so huge trees cannot churn the frame.
