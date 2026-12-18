# Changelog

All notable changes to Dynamic Drive Compaction Manager (DDCM) are documented in this file.

## [0.1.0] - 2026-12-17

Initial org release of Dynamic Drive Compaction Manager (DDCM): a measured-benefit NTFS drive compaction reconciler with a three-pane PowerShell TUI and a headless CLI.

### Added

- Three-pane TUI (framed title bar, actions + DETAILS & STATUS, wide CONSOLE pane, framed hint bar) with merged Scan & Reconcile flow: DRY RUN simulates the full apply (zero mutation, predicted failures listed); RECONCILE applies every finding automatically.
- In-process `FSCTL_SET_COMPRESSION` apply path (18x+ faster than per-file `compact.exe` in local benchmarks), with batched `compact.exe` fallback.
- Findings cache: per-file decisions persisted under `logs\`, reused only on exact size + mtime + settings-fingerprint match (`-NoResume` forces a full scan).
- Opt-in skip profiles (`config\profiles\*.ini`): vcs, build-output, caches, node, python, dotnet, rust — skipped directories are pruned from traversal entirely.
- On-demand elevation: probe-first, dashboard `[E]` manual relaunch, and an elevated worker for mid-operation protected items (scan state preserved).
- Numbered modular test suites (AST/compat, glyphs, engine, scan/reconcile, findings cache, profiles, compact apply, elevation) passing on PowerShell 5.1 and 7+.
