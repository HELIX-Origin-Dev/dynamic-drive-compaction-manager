# Security Policy

## Safety Guarantees

Dynamic Drive Compaction Manager (DDCM) changes NTFS compression state on real files, so it is built to be safe by default:

- **Scan by default changes nothing.** A plain run is a DRY RUN: it scans, samples, and logs findings without mutating anything. The DRY RUN simulation probes each planned item (existence + writable handle) and reports predicted failures; zero writes occur.
- **Measured benefit only.** Files are compressed only when a Deflate sample probe (3x64 KB) proves the ratio beats the threshold, unless explicit override lists say otherwise. Already-compressed formats (media, archives, fonts, disk images) are decompress-by-default.
- **No archives are created, moved, or deleted.** Compaction is native in-place NTFS compression state (`FSCTL_SET_COMPRESSION`), nothing else.
- **On-demand elevation only.** Elevation is probed for and requested only when existing items actually fail the access probe; mid-operation elevation runs as an elevated worker whose result merges back into the live session (the scan is never discarded). Nothing elevates silently, and UAC policy/registry state is never modified.
- **Findings cache integrity.** Resumed decisions require exact size + mtime matches and a settings fingerprint match; anything stale is re-sampled.
- **Reparse-safe traversal.** Junction/symlink directories are listed but never descended into during scans.

## Reporting a Vulnerability

If you discover a safety bug — for example a case where DDCM could compress or decompress files it should never touch, mishandle protected locations, or mishandle elevation — please report it privately via [GitHub Security Advisories](https://github.com/HELIX-Origin-Dev/dynamic-drive-compaction-manager/security/advisories/new).
