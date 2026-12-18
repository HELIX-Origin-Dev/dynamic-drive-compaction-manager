<#
.SYNOPSIS
  Dynamic Drive Compaction Manager — HELIX Origin three-pane TUI + CLI.

.DESCRIPTION
  Reconciles NTFS compression on a drive tree by *measured* benefit:
  sample each candidate file's actual bytes, compress iff it demonstrably
  shrinks - unless a known override list says otherwise.

  Decision order per file (first match wins):
    1. SKIP         system locations, reparse points.
    2. OVERRIDE-OFF known decompress list (already-compressed formats:
                    images, media, archives, disk images, fonts, PDFs)
                    -> decompress, no sampling.
    3. OVERRIDE-ON  known compress list (default *\node_modules\*) and
                    size >= floor -> compress, no sampling.
    4. SCAN         everything else >= floor: sample up to 3x64 KB chunks,
                    Deflate in memory; compress iff ratio <= $MaxRatio.
    5. Below floor  -> decompress.

  Folder desired state: compressed iff keep-tree root or inside one.
  Only mismatches are touched. A plain run is DRY RUN (scan + log
  findings, zero changes); -Reconcile is RECONCILE (scan with cache resume,
  then apply every finding automatically).

  Opt-in skip profiles: list profile names under [profiles] enabled in
  app.ini; each profiles\<name>.ini contributes [skip] paths
  excluded from traversal (see profiles\*.ini shipped examples).

  Interactive three-pane TUI (launched with no parameters in a console):
  actions left, DETAILS & STATUS right, CONSOLE tail below, framed
  bottom bar — Scan & Reconcile, Drive Status, Settings. Headless CLI
  keeps the original preview/apply behaviour. -Json emits the plan
  summary as JSON.

  Modules (mirroring HELIX App Manager): src\Core\config.ps1 (settings/menu
  model), src\Core\engine.ps1 (scan/plan logic), src\UI\frame.ps1
  (three-pane TUI primitives), src\UI\tui.ps1 (views + three-pane loop).

.EXAMPLE
  .\app.cmd                  # interactive TUI (drive menu / dashboard)
  .\app.cmd -Drive E         # CLI preview of E:\
  .\app.cmd -Drive E -Reconcile  # apply logged findings on E:\ (scan first)
  .\app.ps1 -Root D:\Projects -Apply -KeepMinMB 4 -MaxRatio 0.9
#>
[CmdletBinding()]
param(
  [string]$Drive = '',
  [string]$Root = 'D:\',
  [switch]$Reconcile,
  [double]$KeepMinMB = 1.0,
  [double]$MaxRatio = 0.85,
  [string[]]$AlwaysCompressPaths = @('*\node_modules\*'),
  [string[]]$AlwaysDecompressPaths = @(),
  [string[]]$AlwaysDecompressExt = @(
    '.png','.jpg','.jpeg','.gif','.webp','.bmp','.tif','.tiff','.ico','.heic','.avif',
    '.mp3','.mp4','.mkv','.mov','.avi','.webm','.wav','.flac','.ogg','.opus',
    '.zip','.7z','.rar','.gz','.bz2','.xz','.zst','.lz4','.tar','.tgz',
    '.qcow2','.vhd','.vhdx','.vmdk','.img','.iso','.dmg',
    '.woff','.woff2','.ttf','.otf','.eot',
    '.pdf','.epub'
  ),
  [string[]]$KeepDirs = @('node_modules'),
  [string]$FindingsFile = '',
  [string]$ConfigFile = '',
  [switch]$NoResume,
  [switch]$ElevatedWorker,
  [string]$WorkerPlanFile = '',
  [string]$WorkerResultFile = '',
  [string]$WorkerProgressFile = '',
  [switch]$ElevatedBroker,
  [string]$BrokerDir = '',
  [switch]$Json
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Continue'
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }

$scriptRoot = $PSScriptRoot
if (-not $scriptRoot -and $PSCommandPath) { $scriptRoot = Split-Path -Parent $PSCommandPath }

# Bound-parameter flags for ini-default precedence (must be read in entry
# scope: dot-sourced modules see their own empty $PSBoundParameters).
$script:BoundKeepMinMB = $PSBoundParameters.ContainsKey('KeepMinMB')
$script:BoundMaxRatio = $PSBoundParameters.ContainsKey('MaxRatio')
$script:BoundKeepDirs = $PSBoundParameters.ContainsKey('KeepDirs')

# ── Modules (standard layout: src\Core + src\UI; monolith in backup/) ──
. (Join-Path $scriptRoot 'src\Core\elevation.ps1')
. (Join-Path $scriptRoot 'src\Core\config.ps1')
. (Join-Path $scriptRoot 'src\Core\engine.ps1')
. (Join-Path $scriptRoot 'src\UI\frame.ps1')
. (Join-Path $scriptRoot 'src\UI\tui.ps1')

if ($ElevatedBroker) {
  # Resident hidden broker (separate minimized process): hide own
  # console, signal ready, then loop taking ops from cmd.json in the
  # broker dir — each op applies via Invoke-CompactPlan with progress
  # piped (JSONL) to the parent and the result JSON merged back there.
  # Exits when the parent writes broker-stop.flag (checked between ops).
  try {
    if (-not ('HelixWin32.ConsoleWindow' -as [type])) {
      Add-Type -Namespace HelixWin32 -Name ConsoleWindow -MemberDefinition '
        [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
        [DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
      '
    }
    $workerHwnd = [HelixWin32.ConsoleWindow]::GetConsoleWindow()
    if ($workerHwnd -ne [IntPtr]::Zero) { $null = [HelixWin32.ConsoleWindow]::ShowWindow($workerHwnd, 0) }
  } catch { }
  $null = New-Item -ItemType Directory -Path $BrokerDir -Force
  Set-Content -LiteralPath (Join-Path $BrokerDir 'broker.pid') -Value $PID -Encoding ASCII
  Set-Content -LiteralPath (Join-Path $BrokerDir 'broker-ready.flag') -Value '' -Encoding ASCII
  $stopFile = Join-Path $BrokerDir 'broker-stop.flag'
  $cmdFile = Join-Path $BrokerDir 'cmd.json'
  while (-not (Test-Path -LiteralPath $stopFile)) {
    if (Test-Path -LiteralPath $cmdFile) {
      $cmd = $null
      $cmdResultObj = $null
      try {
        $cmd = Get-Content -LiteralPath $cmdFile -Raw -Encoding UTF8 | ConvertFrom-Json
        Remove-Item -LiteralPath $cmdFile -Force -ErrorAction SilentlyContinue
        $brokerPlanRaw = Get-Content -LiteralPath $cmd.PlanFile -Raw -Encoding UTF8 | ConvertFrom-Json
        $brokerPlan = @($brokerPlanRaw)
        $brokerItems = @($brokerPlan | ForEach-Object { [pscustomobject]@{ Path = [string]$_.Path; Action = [string]$_.Action } })
        $brokerProgressPath = [string]$cmd.ProgressFile
        $brokerProgress = {
          param($pct, $status, $detailPath)
          try {
            [pscustomobject]@{ pct = [int]$pct; status = [string]$status; detail = [string]$detailPath } |
              ConvertTo-Json -Compress | Add-Content -LiteralPath $brokerProgressPath -Encoding UTF8
          } catch { }
        }
        $brokerApplyResult = Invoke-CompactPlan -Items $brokerItems -ProgressCallback $brokerProgress
        $cmdResultObj = [pscustomobject]@{ Success = $true; Applied = $brokerApplyResult.Applied; Failed = @($brokerApplyResult.Failed) }
      } catch {
        $cmdResultObj = [pscustomobject]@{ Success = $false; Error = $_.Exception.Message }
      }
      if ($null -ne $cmd) {
        try {
          $tmpResult = ([string]$cmd.ResultFile) + '.tmp'
          $cmdResultObj | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $tmpResult -Encoding UTF8
          Move-Item -LiteralPath $tmpResult -Destination ([string]$cmd.ResultFile) -Force
        } catch { }
      }
    }
    Start-Sleep -Milliseconds 200
  }
  exit 0
}

if ($ElevatedWorker) {
  # Elevated worker (separate process): apply the plan handed over by
  # the parent, write the result JSON, exit. The parent keeps its
  # scan/TUI state and stays the visible window: this console hides
  # itself (an elevated process always gets its own window under UAC —
  # it cannot join the parent's console), and progress is piped back
  # to the parent as JSONL lines it polls and renders in place.
  try {
    if (-not ('HelixWin32.ConsoleWindow' -as [type])) {
      Add-Type -Namespace HelixWin32 -Name ConsoleWindow -MemberDefinition '
        [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
        [DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
      '
    }
    $workerHwnd = [HelixWin32.ConsoleWindow]::GetConsoleWindow()
    if ($workerHwnd -ne [IntPtr]::Zero) { $null = [HelixWin32.ConsoleWindow]::ShowWindow($workerHwnd, 0) }
  } catch { }
  # Assign first, then wrap: in PS 5.1 a JSON array piped through
  # ConvertFrom-Json arrives as one Object[] blob, not enumerated items.
  $workerPlanRaw = Get-Content -LiteralPath $WorkerPlanFile -Raw -Encoding UTF8 | ConvertFrom-Json
  $workerPlan = @($workerPlanRaw)
  $workerItems = @($workerPlan | ForEach-Object { [pscustomobject]@{ Path = [string]$_.Path; Action = [string]$_.Action } })
  $workerProgress = $null
  if ($WorkerProgressFile) {
    $workerProgress = {
      param($pct, $status, $detailPath)
      try {
        [pscustomobject]@{ pct = [int]$pct; status = [string]$status; detail = [string]$detailPath } |
          ConvertTo-Json -Compress | Add-Content -LiteralPath $WorkerProgressFile -Encoding UTF8
      } catch { }
    }
  }
  $workerResult = Invoke-CompactPlan -Items $workerItems -ProgressCallback $workerProgress
  [pscustomobject]@{ Applied = $workerResult.Applied; Failed = @($workerResult.Failed) } |
    ConvertTo-Json -Depth 3 | Set-Content -LiteralPath $WorkerResultFile -Encoding UTF8
  exit 0
}

if (@($script:ProfileWarnings).Count -gt 0) {
  $script:LastOutput = @($script:ProfileWarnings | ForEach-Object { "Profile warning: $_" })
}

# ── Entry ────────────────────────────────────────────────────────────────────
$rootExplicit = $PSBoundParameters.ContainsKey('Root')
$cliRequested = $rootExplicit -or [bool]$Drive -or $Reconcile.IsPresent -or $Json.IsPresent -or $ElevatedWorker.IsPresent

function Resolve-Root {
  if (-not $rootExplicit -and $Drive) {
    $letter = ($Drive -replace '[^A-Za-z]', '').ToUpperInvariant()
    if ($letter.Length -ne 1) { throw "Invalid -Drive value '$Drive' (expected a single drive letter)." }
    $script:Root = "$letter`:\"
  }
  if (-not $script:Root.EndsWith('\')) { $script:Root += '\' }
  if (-not (Test-Path -LiteralPath $script:Root)) { throw "Root not found: $script:Root" }
}

if (-not $cliRequested -and [Environment]::UserInteractive -and -not [Console]::IsInputRedirected -and -not [Console]::IsOutputRedirected) {
  try { $host.UI.RawUI.WindowTitle = 'DDCM — HELIX Origin' } catch { }
  try {
    Start-DynamicCompressionTui
  } catch {
    $errText = ($_ | Out-String)
    try { [Console]::CursorVisible = $true } catch { }
    Clear-Host
    Write-Host 'Dynamic Drive Compaction Manager — TUI crashed. Error:' -ForegroundColor Red
    Write-Host $errText -ForegroundColor Yellow
    Write-Host 'Press any key to exit...'
    try { $null = [Console]::ReadKey($true) } catch { }
    exit 1
  }
  return
}

# Headless/CLI path (original behaviour, preserved).
Resolve-Root
if (-not $Json) {
  Write-Host "Root: $Root  Mode: $(if ($Reconcile) { 'RECONCILE' } else { 'DRY RUN (scan only; pass -Reconcile to apply)' })"
  Write-Host "Floor: $KeepMinMB MB; scan threshold: ratio <= $MaxRatio; overrides win over scan both ways."
  Write-Host ''
}
$rootDriveInfo = Get-PSDrive -Name $Root.Substring(0, 1) -ErrorAction SilentlyContinue
$driveUsedBytes = if ($rootDriveInfo -and $rootDriveInfo.Used) { [int64]$rootDriveInfo.Used } else { 0 }
$findingsFileToUse = ''
if (-not $NoResume) {
  $findingsFileToUse = if ($FindingsFile) { $FindingsFile } else { Get-FindingsFilePath -RootPath $Root }
}
if (-not $Json) { Write-Host 'Scanning (samples only)...' }
$scan = Invoke-CompressionScan -RootPath $Root -DriveUsedBytes $driveUsedBytes -FindingsFile $findingsFileToUse
$planItems = @($scan.Plan)
$toCompress = @($planItems | Where-Object { $_.Action -eq 'compress' })
$toDecompress = @($planItems | Where-Object { $_.Action -eq 'decompress' })
$compressBytes = [int64]0
foreach ($i in $toCompress) { $compressBytes += $i.Size }
$decompressBytes = [int64]0
foreach ($i in $toDecompress) { $decompressBytes += $i.Size }
if ($Json) {
  [pscustomobject]@{
    Root = $Root; Mode = $script:Settings.Mode; Scanned = $scan.Scanned; Cached = $scan.Cached
    CompressCount = $toCompress.Count; CompressBytes = $compressBytes
    DecompressCount = $toDecompress.Count; DecompressBytes = $decompressBytes
    Stats = $scan.Stats
    Plan = $planItems
  } | ConvertTo-Json -Depth 5
  return
}
Write-Host ("Files to COMPRESS:   {0} files, {1:N2} GB" -f $toCompress.Count, ($compressBytes / 1GB))
Write-Host ("Files to DECOMPRESS: {0} files, {1:N2} GB" -f $toDecompress.Count, ($decompressBytes / 1GB))
Write-Host ("Folders to compress: {0}; folders to decompress: {1}" -f @($planItems | Where-Object { $_.IsDir -and $_.Action -eq 'compress' }).Count, @($planItems | Where-Object { $_.IsDir -and $_.Action -eq 'decompress' }).Count)
Write-Host 'Decision sources (all scanned files):'
foreach ($k in ($scan.Stats.Keys | Sort-Object)) { Write-Host ("  {0}: {1}" -f $k, $scan.Stats[$k]) }
if ($scan.Cached -gt 0) { Write-Host ("Findings cache: {0} file(s) reused unchanged; rest re-sampled. (Pass -NoResume to force a full scan.)" -f $scan.Cached) }
Write-Host ''
if ($Reconcile) {
  # On-demand elevation: the scan flagged access failures on planned
  # items (NeedsElevation); relaunch elevated ONLY when flagged (protected
  # locations). User-owned trees reconcile unelevated, no UAC prompt.
  # Scan doubles as access probe: planned items carry NeedsElevation.
  $needsElevation = @($planItems | Where-Object { $_.PSObject.Properties['NeedsElevation'] -and $_.NeedsElevation }).Count -gt 0
  if ($needsElevation -and -not $script:IsAdmin) {
    # Elevated worker applies the plan; this process (and its scan
    # state) stays alive and continues from the worker result.
    Write-Host 'Some items need administrator privileges; applying via elevated worker (approve the UAC prompt)...'
    try {
      $cliWorkerProgress = {
        param($pct, $status, $detailPath)
        Write-Host "  [elevated worker $pct%] $status"
      }
      $elevResult = Invoke-ElevatedCompact -Items $planItems -EntryScriptPath (Join-Path $scriptRoot 'app.ps1') -ProgressCallback $cliWorkerProgress
      Write-Host ("Done. Applied {0} change(s); failed: {1}." -f $elevResult.Applied, @($elevResult.Failed).Count)
      exit 0
    } catch {
      Write-Host "Elevation cancelled or failed: $($_.Exception.Message)" -ForegroundColor Red
      exit 2
    }
  }
  $result = Invoke-CompactPlan -Items $planItems
  Write-Host ("Done. Applied {0} change(s); failed: {1}." -f $result.Applied, $result.Failed.Count)
} else {
  $dryResult = Invoke-CompactPlan -Items $planItems -DryRun
  Write-Host ("DRY RUN: {0} change(s) would be applied; {1} would fail. No changes made." -f $dryResult.WouldApply, @($dryResult.Failed).Count)
  foreach ($failedPath in @($dryResult.Failed)) { Write-Host "  would fail: $failedPath" }
}
