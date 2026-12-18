# ROADMAP — Dynamic Drive Compaction Manager (2026-12-17)

## Current state
Rewritten 2026-12-17: flat modular structure (config/engine/frame/tui +
`app.ps1` entry) and App Manager-style three-pane TUI, replacing
the two-pane monolith. Engine logic verbatim; CLI parity proven against
the backed-up monolith on a scratch tree; TUI visually confirmed by the
user 2026-12-17. Details in HANDOFF.md.

## Done (2026-12-17)
- Moved to `D:\Tools\Dynamic Drive Compaction Manager`; renamed to one-word
  `app.ps1` / `app.cmd`; monolith backed up in
  `backup\20261217-pre-rewrite\`.
- Modular split mirroring HELIX App Manager.
- Three-pane TUI: aligned/margined panes, framed title/bottom bars,
  console tail, content-only redraws, details wrap/colorize via shared
  frame primitives, progress via Format-ProgressLines.
- Invoke-TuiList interaction contract preserved (filter/multiselect/paging).
- Single Scan & Reconcile flow with DRY RUN/RECONCILE modes (merged back
  2026-12-17: reconcile scans anyway, so the split menu was redundant):
  one run scans (findings-cache accelerated), then DRY RUN reports the
  plan (changes nothing) and RECONCILE applies every finding
  automatically (no selectable plan menu / manual picking); console log
  is appended to, never replaced, at scan finish. Covered by
  tests\04-ScanReconcile.Tests.ps1 (PS 5.1 + 7).
- Findings cache for resumable scans: per-file decisions persisted to
  `logs\findings-<drive>-<root-hash>.json`; unchanged files (size +
  mtime) are reused without re-sampling, changed/new files re-decided,
  whole cache invalidated on schema/root/settings-fingerprint mismatch
  (`-NoResume` opts out). Covered by tests\05-FindingsCache.Tests.ps1.

## Next / queue
- [x] User visual pass: Dashboard → Drive Status → Settings → Scan &
      Reconcile. Confirmed good on first launch (2026-12-17).
- [x] Reconcile smoke test on a scratch tree (never a real drive): Scan
      logged findings, Reconcile applied them, and real compact.exe effects
      were verified by attribute (compressible .txt gained the Compressed
      bit; pre-compressed known-ext .png lost it). Scratch harness:
      D:\Tools\opencode-scratch\dcm-reconcile-smoke.ps1.
- [x] Opt-in skip profiles via `app.ini` + `profiles\*.ini`
      (vcs / build-output / caches shipped; merged into traversal skips,
      fingerprint-aware). Covered by tests\06-Profiles.Tests.ps1.
- [x] Persist defaults in `app.ini` [settings]
      (KeepMinMB/MaxRatio/KeepDirs; explicit CLI param > ini > entry
      default, bad values warn + ignored). Covered by
      tests\06-Profiles.Tests.ps1 + entry precedence smoke.
- [x] Progress redraw coalescing: Show-TuiProgressFrame appends every
      log line but redraws at most every 100ms (final 100% frame always
      draws), so huge-tree callback frequency cannot churn the console.
      Covered by tests\04-ScanReconcile.Tests.ps1.

- [x] Self-elevation adopted (trio pattern): dashboard `[E] Elevate
      Admin` + title-bar privilege label (ADMIN/STANDARD); CLI
      `-Reconcile` relaunches elevated when unelevated (protected
      locations need it). Covered by tests\08-Elevation.Tests.ps1.

## Org adoption (rename performed 2026-12-17)
Renamed to **Dynamic Drive Compaction Manager (DDCM)** — the name reflects
what it manages: native NTFS drive compaction state (compress/decompress
reconciliation), not archive compression. Done locally:
- [x] Moved to `repos\dynamic-drive-compaction-manager`; entry stays the
      generic `app.ps1`/`app.cmd` (mandatory generic naming); window/title/
      help branding -> Dynamic Drive Compaction Manager (`DYNAMIC DRIVE
      COMPACTION` dashboard title); identifiers `Dcm`->`Ddcm`, temp prefix
      `dcm-`->`ddcm-`; hardcoded script-root fallback removed.
- [x] Org repo baseline scaffolded: README/LICENSE (MIT)/SECURITY/
      CODE_OF_CONDUCT/.gitignore (HANDOFF/logs/backup excluded), VERSION
      `0.1.0`, CHANGELOG, `.github/hub.json`, CI thin-caller (lab
      `powershell` profile, `-Root . -Json` smoke).
- [x] Numbered test suites + modular Core/UI layout kept as-is.
Done (2026-12-17, adoption completed in the same pass):
- [x] GitHub repo `HELIX-Origin-Dev/dynamic-drive-compaction-manager`
      created, initial commit + push; remaining standard workflows
      (release/CodeQL/labels/stale/triage/announce/pages) shipped;
      portal docs site + targeted branding kit generated (hub catalog
      icons/previews wired).
- [x] Registered in lab `org-projects.json` (lab f7e32b9).
- [x] `v0.1.0` cut with template release notes and announced via the
      unified announcer; global HANDOFF/ROADMAP updated. Repo topics set
      incl. `helix-cat-windows` (health endpoint verified: Windows Tools
      category, needsTopic false). Post-cut fixes rode main: workflow
      YAML LF endings, PS 5.1 ConvertFrom-Json worker fix, UTF-8 BOMs
      (global suite PASS locally). Lesson recorded globally: adoption
      jumped ahead of personal verification on this pass — rename ≠
      adopt; fix issues as they arise.

## Rules for future work
- Engine behavior changes require a monolith-parity check on a scratch
  tree (same plan counts/sources) before/after.
- Scan by default (changes nothing); never reconcile against real user trees
  unprompted. Verification trees live in D:\Tools\opencode-scratch.
- Update HANDOFF.md + this file in the same pass as any change.
