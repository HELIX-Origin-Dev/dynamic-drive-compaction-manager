Dynamic Drive Compaction Manager (DDCM)
=======================================

Measured-benefit NTFS drive compaction reconciler for Windows:
a three-pane PowerShell 5.1 & 7+ TUI plus headless CLI built by
HELIX Origin. It scans a drive or folder, samples each candidate
file, and reconciles native NTFS compression state -- compressing
only what measurably shrinks, decompressing what should never have
been compressed. No archives are created, moved, or deleted.

Quick start
-----------
  app.cmd                      Interactive TUI (no arguments)
  app.ps1 -Drive D             Dry-run scan of drive D (changes nothing)
  app.ps1 -Root .\folder -Json  Folder scan as JSON
  app.ps1 -Drive D -Reconcile  Scan (cache-accelerated), then apply

A plain run is a DRY RUN simulation with zero mutation; -Reconcile
applies every finding automatically. Configuration lives in
config\app.ini (opt-in skip profiles in config\profiles\).
Findings cache and logs live in logs\.

Requirements: Windows 10/11 on NTFS, Windows PowerShell 5.1 or
PowerShell 7+ (app.cmd resolves portable PS7 first, then installed
PS7, then 5.1). No dependencies.

License: MIT (see LICENSE).
Documentation: https://dynamic-drive-compaction-manager.helix-origin.club/
