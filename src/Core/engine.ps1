# engine.ps1 — measured-benefit NTFS compression engine (decision order,
# sampling, scan + compact plan execution, drive rows). Logic unchanged
# from the pre-rewrite monolith; dot-sourced by app.ps1.

# ── Engine ───────────────────────────────────────────────────────────────────
function Test-InKeepTree([string]$Path) {
  foreach ($k in $KeepDirs) {
    if ($Path -match ('\\' + [regex]::Escape($k) + '(\\|$)')) { return $true }
  }
  return $false
}

function Test-MatchesAny([string]$Path, [string[]]$Patterns) {
  foreach ($p in $Patterns) { if ($Path -like $p) { return $true } }
  return $false
}

function Get-SampleRatio([string]$Path) {
  # Deflate-ratio probe on up to 3x64 KB samples (start/middle/end).
  $stream = $null
  try {
    $stream = [IO.File]::OpenRead($Path)
    $samples = New-Object System.Collections.Generic.List[byte]
    $chunk = 64KB
    $offsets = @(0, [Math]::Max(0, [int64]($stream.Length / 2 - $chunk / 2)), [Math]::Max(0, $stream.Length - $chunk))
    foreach ($off in ($offsets | Select-Object -Unique)) {
      $stream.Seek($off, [IO.SeekOrigin]::Begin) | Out-Null
      $buf = New-Object byte[] $chunk
      $read = $stream.Read($buf, 0, $chunk)
      if ($read -gt 0) { $samples.AddRange([byte[]]$buf[0..($read - 1)]) }
    }
    if ($samples.Count -eq 0) { return $null }
    $ms = New-Object IO.MemoryStream
    $deflate = New-Object IO.Compression.DeflateStream($ms, [IO.Compression.CompressionLevel]::Optimal)
    $deflate.Write($samples.ToArray(), 0, $samples.Count)
    $deflate.Close()
    $ratio = $ms.Length / [double]$samples.Count
    $ms.Dispose()
    return $ratio
  } catch { return $null }
  finally { if ($stream) { $stream.Dispose() } }
}

function Get-FileDecision([System.IO.FileInfo]$File) {
  # Returns [pscustomobject]@{ Action; Source; Ratio } - Action: compress|decompress
  $path = $File.FullName
  $ext = $File.Extension.ToLowerInvariant()
  $floor = [int64]($script:Settings.KeepMinMB * 1MB)
  if ($AlwaysDecompressExt -contains $ext) { return [pscustomobject]@{ Action = 'decompress'; Source = 'known-ext'; Ratio = $null } }
  if (Test-MatchesAny $path $AlwaysDecompressPaths) { return [pscustomobject]@{ Action = 'decompress'; Source = 'known-path'; Ratio = $null } }
  if ($File.Length -lt $floor) { return [pscustomobject]@{ Action = 'decompress'; Source = 'below-floor'; Ratio = $null } }
  if (Test-MatchesAny $path $AlwaysCompressPaths) { return [pscustomobject]@{ Action = 'compress'; Source = 'known-path'; Ratio = $null } }
  $ratio = Get-SampleRatio $path
  if ($null -ne $ratio -and $ratio -le $script:Settings.MaxRatio) {
    return [pscustomobject]@{ Action = 'compress'; Source = 'scan'; Ratio = $ratio }
  }
  return [pscustomobject]@{ Action = 'decompress'; Source = 'scan'; Ratio = $ratio }
}


function ConvertTo-NormalizedRoot {
  param([string]$RootPath)
  $full = [IO.Path]::GetFullPath($RootPath)
  return $full.TrimEnd('\').ToLowerInvariant()
}

function Get-SettingsFingerprint {
  $parts = @(
    "keepminmb=$KeepMinMB",
    "maxratio=$MaxRatio",
    "compressedbit=$([int]$CompressedBit)",
    "skiptop=$((@($SkipTop) | Sort-Object) -join ',')",
    "keepdirs=$((@($KeepDirs) | Sort-Object) -join ',')",
    "alwayscompress=$((@($AlwaysCompressPaths) | Sort-Object) -join ',')",
    "alwaysdecompress=$((@($AlwaysDecompressPaths) | Sort-Object) -join ',')",
    "alwaysdecompressext=$((@($AlwaysDecompressExt) | Sort-Object) -join ',')"
  )
  $bytes = [Text.Encoding]::UTF8.GetBytes(($parts -join "`n"))
  $sha = [Security.Cryptography.SHA256]::Create()
  try { $hashBytes = $sha.ComputeHash($bytes) } finally { $sha.Dispose() }
  return (($hashBytes | ForEach-Object { $_.ToString('x2') }) -join '')
}

function Read-FindingsCache {
  param([string]$Path, [string]$RootPath, [string]$Fingerprint)
  if (-not (Test-Path -LiteralPath $Path)) { return $null }
  try {
    $obj = Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json
    if ([int]$obj.schema -ne 1) { return $null }
    if ([string]$obj.root -ne (ConvertTo-NormalizedRoot $RootPath)) { return $null }
    if ([string]$obj.fingerprint -ne $Fingerprint) { return $null }
    $entries = @{}
    foreach ($prop in $obj.entries.PSObject.Properties) { $entries[$prop.Name] = $prop.Value }
    return $entries
  } catch { return $null }
}

function Save-FindingsCache {
  param([string]$Path, [string]$RootPath, [string]$Fingerprint, [hashtable]$Entries)
  try {
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $payload = [ordered]@{
      schema      = 1
      root        = (ConvertTo-NormalizedRoot $RootPath)
      fingerprint = $Fingerprint
      createdUtc  = (Get-Date).ToUniversalTime().ToString('o')
      entries     = $Entries
    }
    $tmp = "$Path.tmp-$PID"
    $payload | ConvertTo-Json -Depth 4 -Compress | Set-Content -LiteralPath $tmp -Encoding UTF8
    Move-Item -LiteralPath $tmp -Destination $Path -Force
  } catch { }
}

function Get-FindingsFilePath {
  param([string]$RootPath)
  $normalized = ConvertTo-NormalizedRoot $RootPath
  $bytes = [Text.Encoding]::UTF8.GetBytes($normalized)
  $sha = [Security.Cryptography.SHA256]::Create()
  try { $hashBytes = $sha.ComputeHash($bytes) } finally { $sha.Dispose() }
  $hash = (($hashBytes | ForEach-Object { $_.ToString('x2') }) -join '').Substring(0, 12)
  $drive = 'root'
  if ($normalized.Length -ge 2 -and $normalized[1] -eq ':') { $drive = $normalized.Substring(0, 1) }
  $dir = $null
  try { $dir = $script:FindingsDir } catch { }
  if (-not $dir) { $dir = Join-Path ([IO.Path]::GetTempPath()) 'ddcm-logs' }
  return (Join-Path $dir "findings-$drive-$hash.json")
}

function Initialize-NtfsCompressionType {
  $existing = Get-Variable -Name NtfsTypeReady -Scope Script -ErrorAction SilentlyContinue
  if ($existing) { return [bool]$existing.Value }
  $script:NtfsTypeReady = $false
  try {
    if (-not ([System.Management.Automation.PSTypeName]'HelixNtfsCompression').Type) {
      Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;
public static class HelixNtfsCompression {
  [DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)]
  static extern SafeFileHandle CreateFile(string name, uint access, uint share, IntPtr sec, uint creation, uint flags, IntPtr template);
  [DllImport("kernel32.dll", SetLastError=true)]
  static extern bool DeviceIoControl(SafeFileHandle h, uint code, byte[] inBuf, uint inSize, byte[] outBuf, uint outSize, out uint returned, IntPtr overlapped);
  public static bool Probe(string path) {
    const uint GENERIC_READ_WRITE = 0xC0000000;
    const uint SHARE_ALL = 0x00000001 | 0x00000002 | 0x00000004;
    const uint OPEN_EXISTING = 3;
    const uint BACKUP_SEMANTICS = 0x02000000;
    var h = CreateFile(path, GENERIC_READ_WRITE, SHARE_ALL, IntPtr.Zero, OPEN_EXISTING, BACKUP_SEMANTICS, IntPtr.Zero);
    if (h.IsInvalid) return false;
    h.Dispose();
    return true;
  }
  public static bool Set(string path, bool compress) {
    const uint GENERIC_READ_WRITE = 0xC0000000;
    const uint SHARE_ALL = 0x00000001 | 0x00000002 | 0x00000004;
    const uint OPEN_EXISTING = 3;
    const uint BACKUP_SEMANTICS = 0x02000000;
    var h = CreateFile(path, GENERIC_READ_WRITE, SHARE_ALL, IntPtr.Zero, OPEN_EXISTING, BACKUP_SEMANTICS, IntPtr.Zero);
    if (h.IsInvalid) return false;
    try {
      ushort state = compress ? (ushort)1 : (ushort)0;
      byte[] input = BitConverter.GetBytes(state);
      uint ret;
      return DeviceIoControl(h, 0x9C040, input, (uint)input.Length, null, 0, out ret, IntPtr.Zero);
    } finally { h.Dispose(); }
  }
}
'@
    }
    $script:NtfsTypeReady = $true
  } catch { $script:NtfsTypeReady = $false }
  return [bool]$script:NtfsTypeReady
}

# Writable-access probe for one existing item (scan doubles as the
# elevation probe: planned items are flagged NeedsElevation in-scan, so
# RECONCILE needs no separate probe pass). FSCTL Probe where available;
# managed fallback mirrors Invoke-CompactPlan -DryRun (dirs pass).
function Test-ItemAccessProbe {
  param(
    [Parameter(Mandatory = $true)][string]$Path,
    [bool]$IsDir = $false
  )
  if (Initialize-NtfsCompressionType) {
    try { return [HelixNtfsCompression]::Probe($Path) } catch { return $false }
  }
  if ($IsDir) { return $true }
  $stream = $null
  try {
    $stream = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete)
    return $true
  } catch {
    return $false
  } finally {
    if ($stream) { $stream.Dispose() }
  }
}

function Invoke-CompressionScan {
  param(
    [Parameter(Mandatory = $true)][string]$RootPath,
    [double]$DriveUsedBytes = 0,
    # TUI progress sink: invoked as & $ProgressCallback $Percent $Status $CurrentPath
    # ($Percent = -1 when indeterminate). When set, built-in Write-Progress is
    # NOT used — the caller renders its own bar (right pane of the TUI frame).
    [scriptblock]$ProgressCallback,
    # Findings cache file: unchanged files (size + mtime) reuse their
    # previous decision instead of being re-sampled. Empty = no cache.
    [string]$FindingsFile = ''
  )
  $fingerprint = $null
  $cacheEntries = @{}
  $cacheLoaded = $false
  if ($FindingsFile) {
    $fingerprint = Get-SettingsFingerprint
    $loaded = Read-FindingsCache -Path $FindingsFile -RootPath $RootPath -Fingerprint $fingerprint
    if ($null -ne $loaded) { $cacheEntries = $loaded; $cacheLoaded = $true }
    elseif ($ProgressCallback) { $null = & $ProgressCallback 0 'Findings file missing/stale/unreadable - full scan' $FindingsFile }
  }
  $newEntries = @{}
  $cachedHits = 0
  $plan = New-Object System.Collections.Generic.List[object]
  $stats = @{}
  # Already elevated (e.g. relaunched via [E]): access is not in doubt,
  # so the in-scan access probe is skipped entirely — it only probes
  # when the user did not launch with elevated privileges.
  $skipAccessProbe = $false
  try { $skipAccessProbe = [bool]$script:IsAdmin } catch { }
  $script:scanCount = 0
  $script:scannedBytes = [int64]0
  $scanStart = Get-Date
  # Manual DFS walk with $SkipTop pruning: skipped directories are
  # never descended into. (The previous Get-ChildItem -Recurse pipeline
  # enumerated the whole tree and filtered rows afterwards, so skip
  # profiles saved sampling/FSCTL work but not traversal time.)
  # Reparse containers are listed but not descended, matching
  # Get-ChildItem -Recurse (verified on a scratch junction tree).
  $walkStack = New-Object System.Collections.Generic.Stack[object]
  $rootChildren = @(Get-ChildItem -LiteralPath $RootPath -Force -ErrorAction SilentlyContinue)
  for ($ci = $rootChildren.Count - 1; $ci -ge 0; $ci--) { $walkStack.Push($rootChildren[$ci]) }
  while ($walkStack.Count -gt 0) {
    $item = $walkStack.Pop()
    $p = $item.FullName
    $isSkipped = [bool]($SkipTop | Where-Object { $p -like "*\$_\*" -or $p -like "*\$_" -or $p -like "$RootPath$_\*" -or $p -like "$RootPath$_" })
    if (-not $isSkipped) {
      if ($item.PSIsContainer -and -not ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        $children = @(Get-ChildItem -LiteralPath $item.FullName -Force -ErrorAction SilentlyContinue)
        for ($ci = $children.Count - 1; $ci -ge 0; $ci--) { $walkStack.Push($children[$ci]) }
      }
      if (-not ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        if (-not ($FindingsFile -and ([IO.Path]::GetFullPath($item.FullName) -eq [IO.Path]::GetFullPath($FindingsFile)))) {
          $script:scanCount++
          if (-not $item.PSIsContainer) { $script:scannedBytes += $item.Length }
          if ($script:scanCount % 250 -eq 0) {
            $elapsed = (Get-Date) - $scanStart
            $status = "{0} items, {1:N1} GB scanned, elapsed {2:mm\:ss}" -f $script:scanCount, ($script:scannedBytes / 1GB), $elapsed
            $pct = if ($DriveUsedBytes -gt 0) { [Math]::Min(99, [int](100 * $scannedBytes / $DriveUsedBytes)) } else { -1 }
            if ($ProgressCallback) {
              $null = & $ProgressCallback $pct $status $item.FullName
            } elseif ($pct -ge 0) {
              Write-Progress -Activity "Scanning $RootPath" -Status $status -PercentComplete $pct
            } else {
              Write-Progress -Activity "Scanning $RootPath" -Status $status
            }
          }
          $isCompressed = [bool]($item.Attributes -band $CompressedBit)
          if ($item.PSIsContainer) {
            $want = Test-InKeepTree $item.FullName
            if (($want -and -not $isCompressed) -or (-not $want -and $isCompressed)) {
              $plan.Add([pscustomobject]@{
                Path = $item.FullName; IsDir = $true; Action = $(if ($want) { 'compress' } else { 'decompress' })
                Source = 'folder-rule'; Size = [int64]0; Ratio = $null; WasCompressed = $isCompressed
                NeedsElevation = $(if ($skipAccessProbe) { $false } else { -not (Test-ItemAccessProbe -Path $item.FullName -IsDir $true) })
              })
            }
          } else {
            $decision = $null
            $cacheKey = $item.FullName.ToLowerInvariant()
            if ($cacheLoaded -and $cacheEntries.ContainsKey($cacheKey)) {
              $ce = $cacheEntries[$cacheKey]
              if ([int64]$ce.size -eq [int64]$item.Length -and [int64]$ce.mtime -eq [int64]$item.LastWriteTimeUtc.Ticks) {
                $cachedHits++
                $decision = [pscustomobject]@{
                  Action = [string]$ce.action; Source = [string]$ce.source
                  Ratio  = $(if ($null -eq $ce.ratio) { $null } else { [double]$ce.ratio })
                }
              }
            }
            if (-not $decision) { $decision = Get-FileDecision $item }
            if ($FindingsFile) {
              $newEntries[$cacheKey] = @{
                size = [int64]$item.Length; mtime = [int64]$item.LastWriteTimeUtc.Ticks
                action = [string]$decision.Action; source = [string]$decision.Source; ratio = $decision.Ratio
              }
            }
            if (-not $stats.ContainsKey($decision.Source)) { $stats[$decision.Source] = 0 }
            $stats[$decision.Source]++
            $wantCompress = ($decision.Action -eq 'compress')
            if (($wantCompress -and -not $isCompressed) -or (-not $wantCompress -and $isCompressed)) {
              $plan.Add([pscustomobject]@{
                Path = $item.FullName; IsDir = $false; Action = $decision.Action
                Source = $decision.Source; Size = $item.Length; Ratio = $decision.Ratio; WasCompressed = $isCompressed
                NeedsElevation = $(if ($skipAccessProbe) { $false } else { -not (Test-ItemAccessProbe -Path $item.FullName) })
              })
            }
          }
        }
      }
    }
  }
  if ($FindingsFile) {
    if (-not $fingerprint) { $fingerprint = Get-SettingsFingerprint }
    Save-FindingsCache -Path $FindingsFile -RootPath $RootPath -Fingerprint $fingerprint -Entries $newEntries
  }
  if ($ProgressCallback) { $null = & $ProgressCallback 100 'Scan complete' $RootPath }
  else { Write-Progress -Activity "Scanning $RootPath" -Completed }
  return [pscustomobject]@{ Root = $RootPath; Plan = $plan.ToArray(); Stats = $stats; Scanned = $script:scanCount; Cached = $cachedHits; NeedsElevation = @($plan | Where-Object { $_.NeedsElevation }).Count }
}

function Invoke-CompactPlan {
  param(
    [Parameter(Mandatory = $true)][object[]]$Items,
    # TUI progress sink (see Invoke-CompressionScan): & $ProgressCallback $Percent $Status $CurrentPath
    [scriptblock]$ProgressCallback,
    # Proper dry run: simulate the apply (existence + writable-handle
    # probe per item) without mutating anything; predicted failures are
    # reported in Failed and successes counted in WouldApply (Applied=0).
    [switch]$DryRun
  )
  $failed = New-Object System.Collections.Generic.List[string]

  # Primary path: in-process FSCTL_SET_COMPRESSION (0x9C040) — no process
  # spawn per item (benchmark on 400 files: 0.91s vs 16.87s sequential
  # compact.exe, 1.22s batched). Handle needs GENERIC_READ|GENERIC_WRITE
  # (write-only is denied, error 5). Fallback when the type cannot load
  # (e.g. constrained language mode): batched compact.exe chunks.
  $useFsctl = Initialize-NtfsCompressionType

  $done = 0
  $reportProgress = {
    param([string]$Shown)
    $pct = if ($Items.Count -gt 0) { [int](100 * $done / $Items.Count) } else { 100 }
    if ($ProgressCallback) {
      $null = & $ProgressCallback ([Math]::Min(100, $pct)) "$done / $($Items.Count)" $Shown
    } else {
      # CLI host progress: truncate the path so the status line fits the
      # console width (host bar decorations add ~40 chars).
      $shownPath = $Shown
      try { $hostW = $host.UI.RawUI.WindowSize.Width } catch { $hostW = 120 }
      $budget = [Math]::Max(24, $hostW - 40)
      if ($shownPath.Length -gt $budget) { $shownPath = '...' + $shownPath.Substring($shownPath.Length - ($budget - 3)) }
      Write-Progress -Activity 'Applying compression changes' -Status "$done / $($Items.Count)  $shownPath" -PercentComplete ([Math]::Min(100, $pct))
    }
  }

  if ($DryRun) {
    foreach ($item in $Items) {
      $done++
      if ($done % 25 -eq 0 -or $done -eq $Items.Count) {
        $shown = $item.Path
        if ($shown.Length -gt 90) { $shown = '...' + $shown.Substring($shown.Length - 87) }
        & $reportProgress $shown
      }
      $predictedOk = $false
      if (Test-Path -LiteralPath $item.Path) {
        if ($useFsctl) {
          try { $predictedOk = [HelixNtfsCompression]::Probe($item.Path) } catch { $predictedOk = $false }
        } else {
          try {
            $isDir = (Get-Item -LiteralPath $item.Path).PSIsContainer
            if ($isDir) { $predictedOk = $true }
            else {
              $stream = [IO.File]::Open($item.Path, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete)
              $stream.Dispose()
              $predictedOk = $true
            }
          } catch { $predictedOk = $false }
        }
      }
      if (-not $predictedOk) { $failed.Add($item.Path) }
    }
    if ($ProgressCallback) { $null = & $ProgressCallback 100 'Dry run complete' '' }
    else { Write-Progress -Activity 'Applying compression changes' -Completed }
    return [pscustomobject]@{ Applied = 0; WouldApply = $Items.Count - $failed.Count; Failed = $failed.ToArray(); DryRun = $true }
  }

  if ($useFsctl) {
    foreach ($item in $Items) {
      $done++
      if ($done % 25 -eq 0 -or $done -eq $Items.Count) {
        $shown = $item.Path
        if ($shown.Length -gt 90) { $shown = '...' + $shown.Substring($shown.Length - 87) }
        & $reportProgress $shown
      }
      $ok = $false
      try { $ok = [HelixNtfsCompression]::Set($item.Path, $item.Action -eq 'compress') } catch { $ok = $false }
      if (-not $ok) { $failed.Add($item.Path) }
    }
  } else {
    foreach ($actionGroup in @('compress', 'decompress')) {
      $group = @($Items | Where-Object { $_.Action -eq $actionGroup })
      if ($group.Count -eq 0) { continue }
      $switch = if ($actionGroup -eq 'compress') { '/C' } else { '/U' }
      for ($i = 0; $i -lt $group.Count; $i += 100) {
        $chunk = $group[$i..([Math]::Min($i + 99, $group.Count - 1))]
        $done += $chunk.Count
        $shown = $chunk[$chunk.Count - 1].Path
        if ($shown.Length -gt 90) { $shown = '...' + $shown.Substring($shown.Length - 87) }
        & $reportProgress $shown
        & compact.exe $switch /I /Q @($chunk | ForEach-Object { $_.Path }) | Out-Null
        if ($LASTEXITCODE -ne 0) {
          foreach ($item in $chunk) {
            & compact.exe $switch /I /Q $item.Path | Out-Null
            if ($LASTEXITCODE -ne 0) { $failed.Add($item.Path) }
          }
        }
      }
    }
  }
  if ($ProgressCallback) { $null = & $ProgressCallback 100 'Apply complete' '' }
  else { Write-Progress -Activity 'Applying compression changes' -Completed }
  return [pscustomobject]@{ Applied = $Items.Count - $failed.Count; WouldApply = $Items.Count - $failed.Count; Failed = $failed.ToArray(); DryRun = $false }
}

function Get-DriveRows {
  $rows = @()
  foreach ($d in (Get-PSDrive -PSProvider FileSystem | Where-Object { $_.Root -match '^[A-Za-z]:\\$' } | Sort-Object Name)) {
    $rows += [pscustomobject]@{
      Letter = $d.Name; Root = $d.Root
      UsedGB = if ($d.Used) { [Math]::Round([double]$d.Used / 1GB, 1) } else { 0 }
      FreeGB = if ($null -ne $d.Free) { [Math]::Round([double]$d.Free / 1GB, 1) } else { 0 }
    }
  }
  return $rows
}

# ── TUI theme (HELIX two-pane design) ───────────────────────────────────────

function Format-SizeGB([int64]$Bytes) {
  if ($Bytes -ge 1GB) { return ('{0:N2} GB' -f ($Bytes / 1GB)) }
  if ($Bytes -ge 1MB) { return ('{0:N1} MB' -f ($Bytes / 1MB)) }
  if ($Bytes -ge 1KB) { return ('{0:N1} KB' -f ($Bytes / 1KB)) }
  return "$Bytes B"
}
