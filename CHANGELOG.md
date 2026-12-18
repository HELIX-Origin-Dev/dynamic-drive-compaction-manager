# Changelog

All notable changes to Dynamic Drive Compaction Manager (DDCM) are documented in this file.

## [0.2.0] - 2026-12-18

### Added

- Hidden elevated worker for mid-operation elevation: protected items run in a separate minimized elevated process with progress piped back into the parent TUI — scan/session state is preserved and results merge into the live session (no visible worker window, no host progress bar over the frame).
- Resident elevated broker started once from the dashboard `[E]` key (one UAC consent): later elevation-needing operations go through the broker silently; `[E]` also works from list menus, and the access probe is skipped entirely while elevated.
- DDCM project abbreviation in identifier contexts (dashboard title bar, test-suite banners, temp/log prefixes, window title) and in portal catalog cards, per the org naming scheme.

### Changed

- List-pane discipline: Settings list rows show short titles only; full current values moved to DETAILS & STATUS.

### Fixed

- UTF-8 BOMs and LF endings on scripts for the org global gate (PowerShell 5.1 misreads non-ASCII without BOM).
- Elevation probe now reports through the TUI progress surface instead of a host progress bar.

## [0.1.0] - 2026-12-17

Initial org release of Dynamic Drive Compaction Manager (DDCM): a measured-benefit NTFS drive compaction reconciler with a three-pane PowerShell TUI and a headless CLI.

### Added

- Three-pane TUI (framed title bar, actions + DETAILS & STATUS, wide CONSOLE pane, framed hint bar) with merged Scan & Reconcile flow: DRY RUN simulates the full apply (zero mutation, predicted failures listed); RECONCILE applies every finding automatically.
- In-process `FSCTL_SET_COMPRESSION` apply path (18x+ faster than per-file `compact.exe` in local benchmarks), with batched `compact.exe` fallback.
- Findings cache: per-file decisions persisted under `logs\`, reused only on exact size + mtime + settings-fingerprint match (`-NoResume` forces a full scan).
- Opt-in skip profiles (`config\profiles\*.ini`): vcs, build-output, caches, node, python, dotnet, rust — skipped directories are pruned from traversal entirely.
- On-demand elevation: probe-first, dashboard `[E]` manual relaunch, and an elevated worker for mid-operation protected items (scan state preserved).
- Numbered modular test suites (AST/compat, glyphs, engine, scan/reconcile, findings cache, profiles, compact apply, elevation) passing on PowerShell 5.1 and 7+.
