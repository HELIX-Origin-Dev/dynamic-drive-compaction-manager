# ── 4. Scan & Reconcile (merged flow, modes back) ────────────────────
Write-Host '[4] Scan & Reconcile Automatic Flow' -ForegroundColor Yellow

$script:Settings = @{ Mode = 'DRY RUN'; KeepMinMB = 1.0; MaxRatio = 0.85; KeepDirs = @('node_modules') }
$script:TuiMenu = @()
$script:NoResume = $false
$script:FindingsFile = ''
$script:scriptRoot = $repoRoot
$script:IsAdmin = $true
$script:ProbeFailExisting = $false
$script:dryCalls = 0
$script:RunStartedAt = Get-Date
. (Join-Path $repoRoot 'src\UI\tui.ps1')
. (Join-Path $repoRoot 'src\Core\engine.ps1')

$script:listCalled = $false
$script:compactItems = $null
$script:compactCalls = 0
$script:drawCalls = 0
$script:lastDetailLines = @()
$script:lastLeftLines = @()
function Draw-ThreePane {
  param([string]$Key, [string]$Title, [string]$LeftTitle, [string[]]$LeftLines, [string[]]$DetailLines, [string]$BottomLeft, [string]$BottomRight)
  $script:drawCalls++
  $script:lastDetailLines = @($DetailLines)
  $script:lastLeftLines = @($LeftLines)
  return $null
}
function Invoke-TuiList {
  param([Parameter(ValueFromRemainingArguments = $true)]$rest)
  $script:listCalled = $true
  return [pscustomobject]@{ Action = 'Back'; Selected = @(); Current = $null; Key = '' }
}
$script:KeyQueue = @()
function Read-TuiKey {
  $k = [ConsoleKey]::Escape
  if ($script:KeyQueue -and $script:KeyQueue.Count -gt 0) {
    $k = $script:KeyQueue[0]
    if ($script:KeyQueue.Count -gt 1) { $script:KeyQueue = @($script:KeyQueue[1..($script:KeyQueue.Count - 1)]) } else { $script:KeyQueue = @() }
  }
  [pscustomobject]@{ Key = $k; KeyChar = [char]0 }
}
function Invoke-CompressionScan {
  param([string]$RootPath, [double]$DriveUsedBytes = 0, [scriptblock]$ProgressCallback, [string]$FindingsFile = '')
  if ($ProgressCallback) {
    $null = & $ProgressCallback 50 '250 items, 0.0 GB scanned, elapsed 00:01' 'D:\streamed\a.txt'
    $null = & $ProgressCallback 99 '500 items, 0.0 GB scanned, elapsed 00:02' 'D:\streamed\b.txt'
  }
  $plan = @(
    [pscustomobject]@{ Path = 'D:\a.txt'; Action = 'compress'; NeedsElevation = [bool]$script:ProbeFailExisting },
    [pscustomobject]@{ Path = 'D:\b.txt'; Action = 'decompress'; NeedsElevation = $false }
  )
  return [pscustomobject]@{ Root = $RootPath; Plan = $plan; Scanned = 500; Cached = 0 }
}
$script:compactDryRun = $false
function Invoke-CompactPlan {
  param([object[]]$Items, [scriptblock]$ProgressCallback, [switch]$DryRun)
  $script:compactCalls++
  $script:compactItems = @($Items)
  $script:compactDryRun = [bool]$DryRun
  if ($DryRun) { $script:dryCalls++ }
  if ($ProgressCallback) { $null = & $ProgressCallback 100 'Apply complete' '' }
  if ($DryRun) {
    $dryFailed = @()
    if ($script:ProbeFailExisting) { $dryFailed = @((Join-Path $repoRoot 'app.ps1')) }
    return [pscustomobject]@{ Applied = 0; WouldApply = @($Items).Count - $dryFailed.Count; Failed = $dryFailed; DryRun = $true }
  }
  return [pscustomobject]@{ Applied = @($Items).Count; WouldApply = @($Items).Count; Failed = @(); DryRun = $false }
}

# DRY RUN: scan + full apply simulation (no mutation), shows no menu.
$script:LastOutput = @()
$script:listCalled = $false; $script:compactCalls = 0; $script:compactDryRun = $false
$script:Settings.Mode = 'DRY RUN'
Show-ScanReconcileView -RootPath $repoRoot
Assert-Test -Name 'DRY RUN simulates the apply via -DryRun plan' -Condition ($script:compactCalls -eq 1 -and $script:compactDryRun)
Assert-Test -Name 'DRY RUN shows no selectable menu' -Condition (-not $script:listCalled)
$logText = $script:LastOutput -join "`n"
Assert-Test -Name 'DRY RUN console log preserved (streamed detail lines kept, stats not duplicated)' -Condition ($logText -like '*D:\streamed\a.txt*' -and $logText -notlike '*250 items*')
Assert-Test -Name 'DRY RUN reports predicted count + no changes made' -Condition ($logText -like '*Scan complete: 2 change(s) planned*' -and $logText -like '*DRY RUN complete: 2 change(s) would be applied*' -and $logText -like '*No changes made*')

# RECONCILE: scan findings reconcile automatically — no menu, no picking.
$script:LastOutput = @()
$script:listCalled = $false; $script:compactCalls = 0; $script:compactItems = $null
$script:Settings.Mode = 'RECONCILE'
Show-ScanReconcileView -RootPath $repoRoot
Assert-Test -Name 'RECONCILE auto-applies all findings (CompactPlan once, all items)' -Condition ($script:compactCalls -eq 1 -and @($script:compactItems).Count -eq 2)
Assert-Test -Name 'RECONCILE runs the plan live (not dry)' -Condition (-not $script:compactDryRun)
Assert-Test -Name 'RECONCILE shows no selectable menu' -Condition (-not $script:listCalled)
$logText2 = $script:LastOutput -join "`n"
Assert-Test -Name 'RECONCILE console carries scan summary + applied result' -Condition ($logText2 -like '*Scan complete: 2 change(s)*' -and $logText2 -like '*Applied 2 change(s).*')

# On-demand elevation: unelevated + probe failures on existing paths
# prompts via confirmation; declining (Esc stub) proceeds unelevated.
$script:LastOutput = @()
$script:listCalled = $false; $script:compactCalls = 0; $script:dryCalls = 0; $script:compactDryRun = $false
$script:IsAdmin = $false; $script:ProbeFailExisting = $true
$script:Settings.Mode = 'RECONCILE'
Show-ScanReconcileView -RootPath $repoRoot
Assert-Test -Name 'Unelevated RECONCILE uses scan access flags (no separate probe pass)' -Condition ($script:dryCalls -eq 0)
Assert-Test -Name 'Declining elevation proceeds unelevated (live apply runs)' -Condition ($script:compactCalls -eq 1 -and -not $script:compactDryRun)
Assert-Test -Name 'Declined elevation still reports applied result' -Condition (($script:LastOutput -join "`n") -like '*Applied 2 change(s).*')
$script:ProbeFailExisting = $false; $script:IsAdmin = $true

# On-demand elevation accepted: elevated worker applies in place (scan
# state preserved), the live in-process plan never runs.
$script:elevatedTaken = $false
function Invoke-ElevatedCompact {
  param([object[]]$Items, [string]$EntryScriptPath, [scriptblock]$ProgressCallback)
  $script:elevatedTaken = $true
  $script:elevatedItems = @($Items)
  if ($ProgressCallback) { $null = & $ProgressCallback 50 '1 / 2' 'D:\a.txt' }
  return [pscustomobject]@{ Applied = @($Items).Count; Failed = @() }
}
$script:LastOutput = @()
$script:compactCalls = 0; $script:dryCalls = 0
$script:IsAdmin = $false; $script:ProbeFailExisting = $true
$script:KeyQueue = @([ConsoleKey]::Y, [ConsoleKey]::Escape)
$script:Settings.Mode = 'RECONCILE'
Show-ScanReconcileView -RootPath $repoRoot
Assert-Test -Name 'Accepted elevation runs the elevated worker in place' -Condition ($script:elevatedTaken -and @($script:elevatedItems).Count -eq 2)
Assert-Test -Name 'Elevated path skips live in-process apply and probe pass' -Condition ($script:compactCalls -eq 0 -and $script:dryCalls -eq 0)
Assert-Test -Name 'Elevated worker result reported in console' -Condition (($script:LastOutput -join "`n") -like '*Applied 2 change(s).*')
$script:ProbeFailExisting = $false; $script:IsAdmin = $true; $script:KeyQueue = @()

# Progress coalescing: rapid callbacks append every log line but redraw
# at most once per 100ms; the final 100% frame always draws.
$script:LastOutput = @()
$script:LastProgressDrawAt = $null
$script:drawCalls = 0
foreach ($n in 1..20) {
  Show-TuiProgressFrame -Title 'Scan & Reconcile' -ProgressLabel 'SCAN PROGRESS:' -Percent 10 -Status "tick $n" -Detail "D:\tick$n.txt" -ContextLines @('Root: D:\')
}
Assert-Test -Name 'Rapid progress callbacks coalesce to one redraw' -Condition ($script:drawCalls -eq 1)
Assert-Test -Name 'Coalesced callbacks still append every detail line' -Condition (($script:LastOutput -join "`n") -like '*tick20.txt*')
Show-TuiProgressFrame -Title 'Scan & Reconcile' -ProgressLabel 'SCAN PROGRESS:' -Percent 100 -Status 'done' -Detail 'D:\' -ContextLines @('Root: D:\')
Assert-Test -Name 'Final 100% progress frame always draws' -Condition ($script:drawCalls -eq 2)

# CURRENT section: structured fields, no current-item path in DETAILS.
$script:LastProgressDrawAt = $null
$script:LastOutput = @()
Show-TuiProgressFrame -Title 'Scan & Reconcile' -ProgressLabel 'SCAN PROGRESS:' -Percent 28 -Status '133250 items, 12.3 GB scanned, elapsed 02:45' -Detail 'D:\current\item.txt' -ContextLines @('Root: D:\')
$detailText = $script:lastDetailLines -join "`n"
Assert-Test -Name 'CURRENT shows Items/Scanned/Elapsed fields' -Condition ($detailText -like '*CURRENT:*' -and $detailText -like '*Items: 133250*' -and $detailText -like '*Scanned: 12.3 GB*' -and $detailText -like '*Elapsed: 02:45*')
Assert-Test -Name 'DETAILS does not show the current item path' -Condition ($detailText -notlike '*current\item.txt*')
Assert-Test -Name 'Console streams detail path but not the stats line' -Condition ((($script:LastOutput -join "`n") -like '*D:\current\item.txt*') -and (($script:LastOutput -join "`n") -notlike '*133250 items*'))

# List rows fit the inset-1 interior: label truncation accounts for
# borders + insets, so rows never overflow into the right border.
# Restore the real Invoke-TuiList (stubbed above), then re-stub only
# draw/key/size so the real row-building loop runs headlessly.
. (Join-Path $repoRoot 'src\UI\tui.ps1')
function Draw-ThreePane {
  param([string]$Key, [string]$Title, [string]$LeftTitle, [string[]]$LeftLines, [string[]]$DetailLines, [string]$BottomLeft, [string]$BottomRight)
  $script:drawCalls++
  $script:lastDetailLines = @($DetailLines)
  $script:lastLeftLines = @($LeftLines)
  return $null
}
$script:KeyQueue = @()
function Read-TuiKey {
  $k = [ConsoleKey]::Escape
  if ($script:KeyQueue -and $script:KeyQueue.Count -gt 0) {
    $k = $script:KeyQueue[0]
    if ($script:KeyQueue.Count -gt 1) { $script:KeyQueue = @($script:KeyQueue[1..($script:KeyQueue.Count - 1)]) } else { $script:KeyQueue = @() }
  }
  [pscustomobject]@{ Key = $k; KeyChar = [char]0 }
}
function Get-TuiSize { [pscustomobject]@{ Width = 120; Height = 40 } }
$script:lastLeftLines = @()
$longItems = @([pscustomobject]@{ Action = 'compress'; Path = 'D:\very\long\path\that\keeps\going\and\going\file.txt'; Source = 'scan'; Size = [int64]12; Ratio = 0.5; WasCompressed = $false; IsDir = $false })
$null = Invoke-TuiList -ViewTitle 'Scan & Reconcile - D:\' -Items $longItems -PrimaryActionLabel 'Apply Selected' `
  -FormatRow {
    param($it)
    [pscustomobject]@{ Badge = '[COMP]'; Label = "$($it.Size)  $($it.Path)"; TruncateLeft = $true; SearchText = $it.Path }
  } `
  -FormatDetail { param($it) "$($it.Action) $($it.Path)" }
$row0 = [string]$script:lastLeftLines[0]
Assert-Test -Name 'List row fits inset interior (<= ListWidth-2)' -Condition ($row0.Length -le 42)
Assert-Test -Name 'List row keeps cursor+checkbox+badge prefix' -Condition ($row0.StartsWith('> [ ] [COMP] ...'))
