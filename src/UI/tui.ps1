# tui.ps1 (rendering layer) — three-pane TUI on HELIX Electron Build Manager's frame
# primitives (frame.ps1): framed title bar, left menu pane, DETAILS & STATUS
# pane, wide CONSOLE pane, framed bottom bar. Frames draw once per view+size;
# navigation/progress updates rewrite only changed interior rows.
# The view functions (Show-DriveStatusView/Settings/ScanReconcile) are
# appended after this segment by the build script; their logic is unchanged
# from the pre-rewrite monolith — only rendering changed.

$script:LastOutput = @()
$script:LastProgressDrawAt = $null
$script:LastResult = ''
$script:FrameDrawn = $false
$script:DrawnKey = ''
$script:DrawnW = 0
$script:DrawnH = 0
$script:PrevLeft = @()
$script:PrevRight = @()
$script:PrevConsole = @()
$script:PrevBottom = ''

function Get-TuiSectionFromTitle {
  param([string]$Title = '')
  if ($Title -like 'Scan & Reconcile*') { return 'Scan & Reconcile' }
  if ($Title -like 'Drive Status*') { return 'Drive Status' }
  if ($Title -like 'Settings*') { return 'Settings' }
  return 'Dashboard'
}

# Left-pane context lines for a section (string form): section name +
# caller context. At the Dashboard the main menu titles are returned.
function Get-TuiSectionLeftLines {
  param([string]$ViewTitle = 'Dashboard', [string[]]$ContextLines = @())
  $section = Get-TuiSectionFromTitle $ViewTitle
  if ($section -eq 'Dashboard') {
    return @($script:TuiMenu | ForEach-Object { "[$($_.Key)] $($_.Title)" })
  }
  $lines = @($section)
  foreach ($c in $ContextLines) { if ($c) { $lines += $c } }
  $lines += ''
  return $lines
}

function Get-ThreePaneGeometry {
  param([int]$TermWidth, [int]$TermHeight)
  $marginX = 1
  $contentX = $marginX
  $contentW = [Math]::Max(10, $TermWidth - (2 * $marginX))
  $listWidth = [Math]::Max(28, [int]($contentW * 0.38))
  $detailWidth = $contentW - $listWidth - 1
  $layout = Get-PaneLayout $TermHeight
  return [pscustomobject]@{
    MarginX = $marginX; ContentX = $contentX; ContentW = $contentW
    ListWidth = $listWidth; DetailWidth = $detailWidth
    PaneHeight = $layout.UpperH; ConsoleTop = $layout.ConsoleTop; ConsoleH = $layout.ConsoleH
  }
}

# Single draw entry for every TUI view (HEBM pattern): full frame on
# view/size change, content-only row updates otherwise. Returns geometry so
# list views can size their pages. Details/console text inset 1, wrapped
# (details) / denoised-tail (console), colorized.
function Draw-ThreePane {
  param(
    [Parameter(Mandatory = $true)][string]$Key,
    [Parameter(Mandatory = $true)][string]$Title,
    [string]$LeftTitle = 'ACTIONS',
    [string[]]$LeftLines = @(),
    [string[]]$DetailLines = @(),
    [string]$BottomLeft = '',
    [string]$BottomRight = ''
  )
  $glyphs = Get-TuiGlyphs
  $size = Get-TuiSize
  if ($script:FrameDrawn -and ($size.Width -ne $script:DrawnW -or $size.Height -ne $script:DrawnH)) {
    $size = Wait-TuiSizeStable
    $script:FrameDrawn = $false
  }
  if ($size.Width -lt 60 -or $size.Height -lt 18) {
    Clear-Host
    Write-Host 'Terminal too small (minimum 60x18). Resize and press any key.'
    $null = [Console]::ReadKey($true)
    $script:FrameDrawn = $false
    return (Get-ThreePaneGeometry -TermWidth $size.Width -TermHeight $size.Height)
  }
  $geo = Get-ThreePaneGeometry -TermWidth $size.Width -TermHeight $size.Height
  $detailWrp = @(Wrap-TextLines -Lines $DetailLines -Width ([Math]::Max(10, $geo.DetailWidth - 4)))
  $bottomKey = "$BottomLeft|$BottomRight"
  $needsFull = (-not $script:FrameDrawn) -or ($script:DrawnKey -ne $Key) -or ($size.Width -ne $script:DrawnW) -or ($size.Height -ne $script:DrawnH)
  if ($needsFull) {
    $privLabel = 'STANDARD'
    try {
      if ($script:IsAdmin) { $privLabel = 'ADMIN' }
      elseif ($script:ElevatedBrokerDir) { $privLabel = 'WORKER' }
    } catch { }
    $envText = "PS $($PSVersionTable.PSVersion.Major).$($PSVersionTable.PSVersion.Minor) | $($script:Settings.Mode) | $privLabel"
    Clear-Host
    Write-TitleBar -Text $Title -RightText $envText -Width $geo.ContentW -Glyphs $glyphs -Left $geo.ContentX
    Write-FrameBox -Title $LeftTitle -Lines $LeftLines -Width $geo.ListWidth -Height $geo.PaneHeight -Left $geo.ContentX -Glyphs $glyphs -BorderColor ([ConsoleColor]::Cyan) -Inset 1 -Colorize
    Write-FrameBox -Title 'DETAILS & STATUS' -Lines $detailWrp -Width $geo.DetailWidth -Height $geo.PaneHeight -Left ($geo.ContentX + $geo.ListWidth + 1) -Glyphs $glyphs -BorderColor ([ConsoleColor]::Gray) -Inset 1 -Colorize
    Write-ConsolePane -Lines $script:LastOutput -Width $geo.ContentW -Top $geo.ConsoleTop -Height $geo.ConsoleH -Title 'CONSOLE' -Glyphs $glyphs -Inset 1 -Left $geo.ContentX -Colorize
    Write-BottomBar -LeftText $BottomLeft -RightText $BottomRight -Width $geo.ContentW -Height $size.Height -Glyphs $glyphs -Left $geo.ContentX
    $script:PrevLeft = @(Get-DisplayedRows -Lines $LeftLines -InnerH ([Math]::Max(0, $geo.PaneHeight - 2)) -Mode 'Start')
    $script:PrevRight = @(Get-DisplayedRows -Lines $detailWrp -InnerH ([Math]::Max(0, $geo.PaneHeight - 2)) -Mode 'Start')
    $script:PrevConsole = @(Get-DisplayedRows -Lines $script:LastOutput -InnerH ([Math]::Max(0, $geo.ConsoleH - 2)) -Mode 'End' -Placeholder '(no output yet — run an action)')
    $script:PrevBottom = $bottomKey
    $script:FrameDrawn = $true; $script:DrawnKey = $Key; $script:DrawnW = $size.Width; $script:DrawnH = $size.Height
  } else {
    $script:PrevLeft = @(Update-BoxContent -Lines $LeftLines -Width $geo.ListWidth -TopRow 3 -Height $geo.PaneHeight -Left $geo.ContentX -Mode 'Start' -PrevLines $script:PrevLeft -Inset 1 -Colorize)
    $script:PrevRight = @(Update-BoxContent -Lines $detailWrp -Width $geo.DetailWidth -TopRow 3 -Height $geo.PaneHeight -Left ($geo.ContentX + $geo.ListWidth + 1) -Mode 'Start' -PrevLines $script:PrevRight -Inset 1 -Colorize)
    $script:PrevConsole = @(Update-BoxContent -Lines $script:LastOutput -Width $geo.ContentW -TopRow $geo.ConsoleTop -Height $geo.ConsoleH -Left $geo.ContentX -Mode 'End' -Placeholder '(no output yet — run an action)' -PrevLines $script:PrevConsole -Inset 1 -Colorize)
    if ($bottomKey -ne $script:PrevBottom) {
      Update-BottomBarText -LeftText $BottomLeft -RightText $BottomRight -Width $geo.ContentW -Height $size.Height -Left $geo.ContentX
      $script:PrevBottom = $bottomKey
    }
  }
  return $geo
}

function Read-TuiKey {
  return [Console]::ReadKey($true)
}

# Scan/apply progress: section context left, custom bar in DETAILS,
# status/detail lines stream into the CONSOLE pane tail.
function Show-TuiProgressFrame {
  param(
    [Parameter(Mandatory = $true)][string]$Title,
    [string]$ProgressLabel = 'PROGRESS:',
    [int]$Percent = -1,
    [string]$Status = '',
    [string]$Detail = '',
    [string[]]$ContextLines = @()
  )
  # Console log streams the current-item lines only; the structured
  # counts/size/elapsed live in DETAILS under CURRENT (below), never
  # duplicated into the log.
  if ($Detail -and ($script:LastOutput.Count -eq 0 -or $script:LastOutput[$script:LastOutput.Count - 1] -ne $Detail)) {
    $script:LastOutput += $Detail
  }
  if ($script:LastOutput.Count -gt 60) { $script:LastOutput = @($script:LastOutput[($script:LastOutput.Count - 60)..($script:LastOutput.Count - 1)]) }
  # Coalesce redraws: log lines above always append, but the frame redraws
  # at most every 100ms (final 100% frame always draws) so huge trees
  # cannot churn the console with per-callback repaints.
  $nowCopy = Get-Date
  if ($Percent -lt 100 -and $script:LastProgressDrawAt -and (($nowCopy - $script:LastProgressDrawAt).TotalMilliseconds -lt 100)) { return }
  $script:LastProgressDrawAt = $nowCopy
  $elapsedSec = [int]((Get-Date) - $script:RunStartedAt).TotalSeconds
  # DETAILS progress block: label, bar, then a CURRENT section of
  # structured fields (Field: Content per line). The current item path
  # is NOT shown here (it streams to the console log above).
  $progressWidth = 60
  try {
    $sizeNow = Get-TuiSize
    $geoNow = Get-ThreePaneGeometry -TermWidth $sizeNow.Width -TermHeight $sizeNow.Height
    $progressWidth = [Math]::Max(10, $geoNow.DetailWidth - 4)
  } catch { }
  $detailLines = @($ProgressLabel)
  $detailLines += @(Format-ProgressLines -Percent $Percent -Activity '' -ElapsedSec $elapsedSec -Width $progressWidth)
  $detailLines += ''
  $detailLines += 'CURRENT:'
  if ($Status -match '^([\d,]+) items, (.+?) scanned, elapsed (\S+)$') {
    $detailLines += @("Items: $($matches[1])", "Scanned: $($matches[2])", "Elapsed: $($matches[3])")
  } elseif ($Status -match '^([\d,]+) / ([\d,]+)$') {
    $detailLines += @("Items: $($matches[1]) / $($matches[2])")
  } elseif ($Status) {
    $detailLines += @("Status: $Status")
  } else {
    $detailLines += @('Status: -')
  }
  $leftLines = @(Get-TuiSectionLeftLines -ViewTitle $Title -ContextLines $ContextLines) + @('WORKING...', 'Please wait.')
  $null = Draw-ThreePane -Key "progress|$Title|$ProgressLabel" -Title $Title -LeftTitle 'ACTIONS' `
    -LeftLines $leftLines -DetailLines $detailLines -BottomLeft 'Working - please wait' -BottomRight $Title
}

function Show-PauseMessage {
  param(
    [string]$Message,
    [ConsoleColor]$Color = [ConsoleColor]::Gray,
    [string]$Detail = '',
    [string]$ViewTitle = 'Dashboard',
    [string[]]$LeftContext = @()
  )
  $script:TuiSection = Get-TuiSectionFromTitle $ViewTitle
  $script:LastOutput += @($Message)
  if ($Detail) { $script:LastOutput += $Detail }
  if ($script:LastOutput.Count -gt 60) { $script:LastOutput = @($script:LastOutput[($script:LastOutput.Count - 60)..($script:LastOutput.Count - 1)]) }
  $detailLines = @($Message)
  if ($Detail) { $detailLines += $Detail }
  $detailLines += @('', 'Press any key to continue...')
  $null = Draw-ThreePane -Key "pause|$ViewTitle|$Message" -Title $ViewTitle `
    -LeftLines @(Get-TuiSectionLeftLines -ViewTitle $ViewTitle -ContextLines $LeftContext) `
    -DetailLines $detailLines -BottomLeft 'Press any key to continue' -BottomRight $ViewTitle
  $null = Read-TuiKey
}

function Read-TuiConfirmation {
  param(
    [string]$Prompt,
    [string]$Detail = '',
    [string]$ViewTitle = 'Dashboard',
    [string[]]$LeftContext = @()
  )
  $script:TuiSection = Get-TuiSectionFromTitle $ViewTitle
  $detailLines = @($Prompt)
  if ($Detail) { $detailLines += $Detail }
  $detailLines += @('', '[Y] Yes', '[N] No')
  $null = Draw-ThreePane -Key "confirm|$ViewTitle|$Prompt" -Title $ViewTitle `
    -LeftLines @(Get-TuiSectionLeftLines -ViewTitle $ViewTitle -ContextLines $LeftContext) `
    -DetailLines $detailLines -BottomLeft '[Y] Yes  [N] No  [Esc] No' -BottomRight $ViewTitle
  while ($true) {
    $k = Read-TuiKey
    if ($k.Key -eq [ConsoleKey]::Y) { return $true }
    if ($k.Key -eq [ConsoleKey]::N -or $k.Key -eq [ConsoleKey]::Escape) { return $false }
  }
}

function Read-TuiTextInput {
  param(
    [string]$Prompt,
    [string]$DefaultValue = '',
    [string]$ViewTitle = 'Dashboard',
    [string[]]$LeftContext = @()
  )
  $script:TuiSection = Get-TuiSectionFromTitle $ViewTitle
  $buffer = ''
  while ($true) {
    $detailLines = @($Prompt)
    if ($DefaultValue) { $detailLines += "[$DefaultValue]" }
    $detailLines += @('', "> $buffer`_")
    $null = Draw-ThreePane -Key "textinput|$ViewTitle|$Prompt" -Title $ViewTitle `
      -LeftLines @(Get-TuiSectionLeftLines -ViewTitle $ViewTitle -ContextLines $LeftContext) `
      -DetailLines $detailLines -BottomLeft '[Enter] Confirm  [Esc] Use default' -BottomRight $ViewTitle
    $k = Read-TuiKey
    if ($k.Key -eq [ConsoleKey]::Enter) {
      $line = $buffer.Trim().Trim('"')
      if ([string]::IsNullOrWhiteSpace($line)) { return $DefaultValue }
      return $line
    }
    if ($k.Key -eq [ConsoleKey]::Escape) { return $DefaultValue }
    if ($k.Key -eq [ConsoleKey]::Backspace) {
      if ($buffer.Length -gt 0) { $buffer = $buffer.Substring(0, $buffer.Length - 1) }
    } elseif ($k.KeyChar -and -not [char]::IsControl($k.KeyChar)) {
      $buffer += $k.KeyChar
    }
  }
}

# Three-pane selectable list (left: items, right: DETAILS & STATUS,
# bottom: CONSOLE tail). Same interaction contract as the pre-rewrite
# two-pane list: filter (/), multiselect (Space/A/N), paging, custom keys.
function Invoke-TuiList {
  param(
    [Parameter(Mandatory = $true)][string]$ViewTitle,
    [Parameter(Mandatory = $true)][AllowEmptyCollection()][object[]]$Items,
    [Parameter(Mandatory = $true)][scriptblock]$FormatRow,
    [scriptblock]$FormatDetail,
    [string]$PrimaryActionLabel = 'Apply Selected',
    [string]$ExtraHints = '',
    [char[]]$CustomKeys = @(),
    [switch]$MultiSelect = $true
  )
  $selectedSet = New-Object 'System.Collections.Generic.HashSet[int]'
  $cursor = 0
  $scroll = 0
  $filterText = ''
  $inSearch = $false
  $script:TuiSection = Get-TuiSectionFromTitle $ViewTitle

  while ($true) {
    $size = Get-TuiSize
    $geo0 = Get-ThreePaneGeometry -TermWidth $size.Width -TermHeight $size.Height
    $pageSize = [Math]::Max(1, $geo0.PaneHeight - 2)
    $filteredIdx = New-Object System.Collections.Generic.List[int]
    for ($i = 0; $i -lt $Items.Count; $i++) {
      $row = & $FormatRow $Items[$i]
      if ([string]::IsNullOrWhiteSpace($filterText) -or ($row.SearchText -and $row.SearchText.IndexOf($filterText, [System.StringComparison]::OrdinalIgnoreCase) -ge 0)) {
        $filteredIdx.Add($i)
      }
    }
    if ($filteredIdx.Count -eq 0) { $cursor = 0; $scroll = 0 }
    else {
      if ($cursor -ge $filteredIdx.Count) { $cursor = $filteredIdx.Count - 1 }
      if ($cursor -lt 0) { $cursor = 0 }
      if ($cursor -lt $scroll) { $scroll = $cursor }
      if ($cursor -ge ($scroll + $pageSize)) { $scroll = $cursor - $pageSize + 1 }
    }
    $end = [Math]::Min($filteredIdx.Count, $scroll + $pageSize)

    $detailLines = @()
    if ($filteredIdx.Count -gt 0 -and $FormatDetail) {
      $detailText = & $FormatDetail $Items[$filteredIdx[$cursor]]
      $detailLines = @($detailText -split '\|' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    }
    if ($detailLines.Count -eq 0) { $detailLines = @('No item highlighted.') }
    $percent = if ($filteredIdx.Count -gt 0) { [int][Math]::Round(100 * $selectedSet.Count / $filteredIdx.Count) } else { 0 }
    $filterVal = if ($inSearch) { "$filterText (typing)" } elseif ($filterText) { $filterText } else { '(none)' }
    $detailLines += ''
    $detailLines += "Selected: $($selectedSet.Count)"
    $detailLines += "Visible: $($filteredIdx.Count)/$($Items.Count)"
    $detailLines += "Filter: $filterVal"
    $detailLines += ''
    $detailLines += 'COMPACT PROGRESS:'
    $detailLines += @(Format-ProgressLines -Percent $percent -Activity 'Selected items' -ElapsedSec 0 -Width ([Math]::Max(10, $geo0.DetailWidth - 4)))

    $leftLines = @()
    for ($v = $scroll; $v -lt $end; $v++) {
      $origIdx = $filteredIdx[$v]
      $item = $Items[$origIdx]
      $row = & $FormatRow $item
      $isCur = ($v -eq $cursor)
      $isSel = $selectedSet.Contains($origIdx)
      $ptr = if ($isCur) { '>' } else { ' ' }
      $box = if ($MultiSelect) { if ($isSel) { '[x]' } else { '[ ]' } } else { '' }
      $badge = ([string]$row.Badge)
      $prefix = "$ptr $box $badge "
      if (-not $MultiSelect) { $prefix = "$ptr $badge " }
      $avail = [Math]::Max(8, $geo0.ListWidth - 4 - $prefix.Length)
      $label = Format-TruncatedText -Text ([string]$row.Label) -MaxLength $avail -FromLeft:([bool]$row.TruncateLeft)
      $leftLines += ($prefix + $label)
    }
    if ($inSearch) { $leftLines += ''; $leftLines += "Filter: $filterText (typing)" }

    $hints = '[Up/Dn] Move  [Left/Right] Page'
    if ($MultiSelect) { $hints += '  [Space] Toggle  [A/N] All/None' }
    $hints += '  [/] Filter'
    if ($PrimaryActionLabel) { $hints += "  [Enter] $PrimaryActionLabel" }
    if ($ExtraHints) { $hints += "  $ExtraHints" }
    $listIsAdmin = $false
    try { $listIsAdmin = [bool]$script:IsAdmin } catch { }
    if (-not $listIsAdmin -and -not $script:ElevatedBrokerDir) { $hints += '  [E] Elevate Admin' }
    $hints += '  [Esc] Back'
    $null = Draw-ThreePane -Key "list|$ViewTitle|$PrimaryActionLabel" -Title $ViewTitle `
      -LeftTitle (Format-TruncatedText -Text $ViewTitle -MaxLength ([Math]::Max(4, $geo0.ListWidth - 6))) `
      -LeftLines $leftLines -DetailLines $detailLines -BottomLeft $hints -BottomRight $ViewTitle

    $k = Read-TuiKey
    if ($inSearch) {
      if ($k.Key -eq [ConsoleKey]::Escape) { $inSearch = $false }
      elseif ($k.Key -eq [ConsoleKey]::Enter) { $inSearch = $false }
      elseif ($k.Key -eq [ConsoleKey]::Backspace) {
        if ($filterText.Length -gt 0) { $filterText = $filterText.Substring(0, $filterText.Length - 1) }
      } elseif ($k.KeyChar -and -not [char]::IsControl($k.KeyChar)) {
        $filterText += $k.KeyChar
      }
      $cursor = 0; $scroll = 0
      continue
    }

    switch ($k.Key) {
      ([ConsoleKey]::Escape) {
        return [pscustomobject]@{ Action = 'Back'; Selected = @(); Current = $null; Key = '' }
      }
      ([ConsoleKey]::E) {
        # Start the resident hidden elevated broker from any list menu:
        # one UAC consent, then elevation pipes through the broker in
        # this window (no relaunch, no new visible window).
        $listIsAdmin = $false
        try { $listIsAdmin = [bool]$script:IsAdmin } catch { }
        if (-not $listIsAdmin -and -not $script:ElevatedBrokerDir) {
          try {
            if (Start-ElevatedBroker -EntryScriptPath (Join-Path $scriptRoot 'app.ps1')) {
              return [pscustomobject]@{ Action = 'Back'; Selected = @(); Current = $null; Key = '' }
            }
          } catch { }
        }
      }
      ([ConsoleKey]::UpArrow) { if ($cursor -gt 0) { $cursor-- } }
      ([ConsoleKey]::DownArrow) { if ($cursor -lt $filteredIdx.Count - 1) { $cursor++ } }
      ([ConsoleKey]::LeftArrow) { $cursor = [Math]::Max(0, $cursor - $pageSize) }
      ([ConsoleKey]::RightArrow) { $cursor = [Math]::Min([Math]::Max(0, $filteredIdx.Count - 1), $cursor + $pageSize) }
      ([ConsoleKey]::Home) { $cursor = 0 }
      ([ConsoleKey]::End) { $cursor = [Math]::Max(0, $filteredIdx.Count - 1) }
      ([ConsoleKey]::Enter) {
        $selected = @($selectedSet | Sort-Object | ForEach-Object { $Items[$_] })
        $current = if ($filteredIdx.Count -gt 0) { $Items[$filteredIdx[$cursor]] } else { $null }
        return [pscustomobject]@{ Action = 'Confirm'; Selected = $selected; Current = $current; Key = '' }
      }
      default {
        $ch = $k.KeyChar
        if ($ch -eq '/') { $inSearch = $true }
        elseif ($ch -eq ' ' -and $MultiSelect -and $filteredIdx.Count -gt 0) {
          $orig = $filteredIdx[$cursor]
          if ($selectedSet.Contains($orig)) { $null = $selectedSet.Remove($orig) } else { $null = $selectedSet.Add($orig) }
        }
        elseif ($ch -eq 'a' -and $MultiSelect) {
          foreach ($idx in $filteredIdx) { $null = $selectedSet.Add($idx) }
        }
        elseif ($ch -eq 'n' -and $MultiSelect) { $selectedSet.Clear() }
        elseif ($CustomKeys -contains $ch) {
          $current = if ($filteredIdx.Count -gt 0) { $Items[$filteredIdx[$cursor]] } else { $null }
          $selected = @($selectedSet | Sort-Object | ForEach-Object { $Items[$_] })
          return [pscustomobject]@{ Action = 'CustomKey'; Selected = $selected; Current = $current; Key = [string]$ch }
        }
      }
    }
  }
}

function Start-DynamicCompressionTui {
  # No auto-maximize (user preference, all HELIX TUIs, 2026-12-17): layout
  # fits the current terminal/cmd size as-is; resizes settle in Draw-ThreePane.
  try { [Console]::CursorVisible = $false } catch { }
  $menuItems = $script:TuiMenu
  $cursor = 0
  try {
    while ($true) {
      $script:TuiSection = 'Dashboard'
      $drives = @(Get-DriveRows)
      $leftLines = @()
      for ($i = 0; $i -lt $menuItems.Count; $i++) {
        $mark = if ($i -eq $cursor) { '>' } else { ' ' }
        $leftLines += "$mark [$($menuItems[$i].Key)] $($menuItems[$i].Title)"
      }
      if ($cursor -ge 0 -and $cursor -lt $menuItems.Count) {
        $leftLines += ''
        $leftLines += $menuItems[$cursor].Desc
      }
      $detailLines = @(
        "Mode: $($script:Settings.Mode)",
        "Floor: $($script:Settings.KeepMinMB) MB",
        "Ratio <=: $($script:Settings.MaxRatio)",
        "Drives: $($drives.Count)",
        $(if ($script:ElevatedBrokerDir) { 'Elevation: hidden worker active (changes apply elevated in this window).' } else { '' }),
        '',
        'NOTES:',
        'Scan measures and logs findings (resumable via the findings cache). In RECONCILE mode every mismatch is then compressed/decompressed automatically.',
        'Known lists (node_modules / media types) override scans.'
      )
      $elevHint = if (-not $script:IsAdmin -and -not $script:ElevatedBrokerDir) { '[E] Elevate Admin  ' } else { '' }
      $null = Draw-ThreePane -Key 'dashboard' -Title 'DDCM' -LeftTitle 'ACTIONS' `
        -LeftLines $leftLines -DetailLines $detailLines `
        -BottomLeft "[Up/Dn] Move  [Enter] Open  $elevHint[Q] Quit" -BottomRight 'Dashboard'

      $k = Read-TuiKey
      if ($k.Key -eq [ConsoleKey]::UpArrow -and $cursor -gt 0) { $cursor-- }
      elseif ($k.Key -eq [ConsoleKey]::DownArrow -and $cursor -lt $menuItems.Count - 1) { $cursor++ }
      elseif ($k.Key -eq [ConsoleKey]::Escape -or $k.KeyChar -eq 'q' -or $k.KeyChar -eq 'Q') { Stop-ElevatedBroker; return }
      elseif ($k.Key -eq [ConsoleKey]::E -and -not $script:IsAdmin -and -not $script:ElevatedBrokerDir) {
        try {
          if (Start-ElevatedBroker -EntryScriptPath (Join-Path $scriptRoot 'app.ps1')) {
            $script:FrameDrawn = $false
          } else {
            Show-PauseMessage -ViewTitle 'Dashboard' -Message 'Elevation cancelled or failed: broker did not signal ready (UAC declined or timed out).' -Color Yellow
          }
        } catch {
          Show-PauseMessage -ViewTitle 'Dashboard' -Message "Elevation cancelled or failed: $($_.Exception.Message)" -Color Yellow
        }
      }
      elseif ($k.Key -eq [ConsoleKey]::Enter -or $k.KeyChar -in @('1', '2', '3')) {
        $choice = if ($k.KeyChar -in @('1', '2', '3')) { [int]$k.KeyChar } else { $cursor + 1 }
        switch ($choice) {
          1 { Show-ScanReconcileView }
          2 { Show-DriveStatusView }
          3 { Show-SettingsView }
        }
        $script:FrameDrawn = $false
      }
    }
  } finally {
    try { [Console]::CursorVisible = $true } catch { }
  }
}

# ── Views (logic unchanged from the pre-rewrite monolith) ───────────────────

function Show-DriveStatusView {
  $drives = @(Get-DriveRows)
  $res = Invoke-TuiList -ViewTitle 'Drive Status' -Items $drives -MultiSelect:$false `
    -PrimaryActionLabel 'Scan & Reconcile This Drive' `
    -FormatRow {
      param($it)
      [pscustomobject]@{
        Badge = "$($it.Letter):"; BadgeColor = [ConsoleColor]::Cyan
        Label = "used $([string]$it.UsedGB) GB - free $([string]$it.FreeGB) GB"
        TruncateLeft = $false
        SearchText = "$($it.Letter) $($it.Root)"
      }
    } `
    -FormatDetail {
      param($it)
      "Drive $($it.Root) | Used: $($it.UsedGB) GB | Free: $($it.FreeGB) GB | Press Enter to scan & reconcile this drive."
    }
  if ($res.Action -eq 'Confirm' -and $res.Current) {
    Show-ScanReconcileView -RootPath $res.Current.Root
  }
}

function Show-SettingsView {
  $floorOptions = @(0.1, 0.5, 1, 2, 4, 8)
  $ratioOptions = @(0.7, 0.8, 0.85, 0.9, 0.95, 1.0)
  while ($true) {
    $items = @(
      [pscustomobject]@{ Key = 'mode';  Label = "Mode: $($script:Settings.Mode)" },
      [pscustomobject]@{ Key = 'floor'; Label = "Keep floor: $($script:Settings.KeepMinMB) MB" },
      [pscustomobject]@{ Key = 'ratio'; Label = "Ratio: $($script:Settings.MaxRatio)" },
      [pscustomobject]@{ Key = 'dirs';  Label = "Keep-trees: $($script:Settings.KeepDirs -join ', ')" }
    )
    $res = Invoke-TuiList -ViewTitle 'Settings' -Items $items -MultiSelect:$false `
      -PrimaryActionLabel 'Change Value' `
      -FormatRow {
        param($it)
        [pscustomobject]@{ Badge = 'SET'; BadgeColor = [ConsoleColor]::Magenta; Label = $it.Label; TruncateLeft = $false; SearchText = $it.Label }
      } `
      -FormatDetail {
        param($it)
        switch ($it.Key) {
          'mode' { "Current: $($script:Settings.Mode) | Enter toggles DRY RUN / RECONCILE. | DRY RUN changes nothing. RECONCILE automatically compresses/decompresses every finding after the scan." }
          'floor' { "Current: $($script:Settings.KeepMinMB) MB | Enter cycles: $($floorOptions -join ', ') MB | Files below this size are always decompressed (no benefit below it)." }
          'ratio' { "Current: $($script:Settings.MaxRatio) | Enter cycles: $($ratioOptions -join ', ') | Scan compresses iff Deflate sample ratio <= threshold. Lower = stricter." }
          default { "Current: $($script:Settings.KeepDirs -join ', ') | Set with -KeepDirs on the command line. | Folders with these names are compress zones (known-path override for large files)." }
        }
      }
    if ($res.Action -ne 'Confirm' -or -not $res.Current) { return }
    switch ($res.Current.Key) {
      'mode' { $script:Settings.Mode = if ($script:Settings.Mode -eq 'RECONCILE') { 'DRY RUN' } else { 'RECONCILE' } }
      'floor' {
        $i = [Array]::IndexOf($floorOptions, [double]$script:Settings.KeepMinMB)
        $script:Settings.KeepMinMB = $floorOptions[($i + 1) % $floorOptions.Count]
      }
      'ratio' {
        $i = [Array]::IndexOf($ratioOptions, [double]$script:Settings.MaxRatio)
        $script:Settings.MaxRatio = $ratioOptions[($i + 1) % $ratioOptions.Count]
      }
      default { Show-PauseMessage -ViewTitle 'Settings' -Message 'Keep-trees are set with -KeepDirs on the command line.' -Color Yellow }
    }
  }
}

function Select-DriveRoot {
  param([string]$ViewName, [string]$ActionLabel)
  $drives = @(Get-DriveRows)
  $pick = Invoke-TuiList -ViewTitle "$ViewName - Choose Drive" -Items $drives -MultiSelect:$false `
    -PrimaryActionLabel $ActionLabel `
    -FormatRow {
      param($it)
      [pscustomobject]@{
        Badge = "$($it.Letter):"; BadgeColor = [ConsoleColor]::Cyan
        Label = "used $([string]$it.UsedGB) GB - free $([string]$it.FreeGB) GB"
        TruncateLeft = $false; SearchText = "$($it.Letter) $($it.Root)"
      }
    } `
    -FormatDetail {
      param($it)
      "$ViewName $($it.Root) | Floor: $($script:Settings.KeepMinMB) MB | Ratio: <= $($script:Settings.MaxRatio)"
    }
  if ($pick.Action -ne 'Confirm' -or -not $pick.Current) { return '' }
  return $pick.Current.Root
}

# Shared measured scan with progress streaming + findings-cache resume.
# Appends the scan-complete summary (and cache-reuse line) to the console
# log; the caller decides what the findings mean (report vs apply).
function Invoke-ScanForRoot {
  param([string]$RootPath, [string]$ViewName)
  $driveInfo = Get-PSDrive -Name $RootPath.Substring(0, 1) -ErrorAction SilentlyContinue
  $usedBytes = if ($driveInfo -and $driveInfo.Used) { [int64]$driveInfo.Used } else { 0 }
  $scanContext = @("Root: $RootPath", "Mode: $($script:Settings.Mode)", "Floor: $($script:Settings.KeepMinMB) MB", "Ratio: <= $($script:Settings.MaxRatio)")
  $findingsPath = ''
  if (-not $NoResume) {
    $findingsPath = if ($FindingsFile) { $FindingsFile } else { Get-FindingsFilePath -RootPath $RootPath }
  }
  $scanProgress = {
    param($pct, $status, $detail)
    Show-TuiProgressFrame -Title $ViewName -ProgressLabel 'SCAN PROGRESS:' -Percent $pct -Status $status -Detail $detail -ContextLines $scanContext
  }
  Show-TuiProgressFrame -Title $ViewName -ProgressLabel 'SCAN PROGRESS:' -Percent 0 -Status "Scanning $RootPath ..." -Detail $RootPath -ContextLines $scanContext
  $script:RunStartedAt = Get-Date
  $scan = Invoke-CompressionScan -RootPath $RootPath -DriveUsedBytes $usedBytes -ProgressCallback $scanProgress -FindingsFile $findingsPath
  $script:LastOutput += @("Scan complete: $(@($scan.Plan).Count) change(s) planned under $RootPath")
  if ($scan.Cached -gt 0) { $script:LastOutput += @("Findings cache: $($scan.Cached) file(s) reused unchanged; rest re-sampled") }
  if ($script:LastOutput.Count -gt 60) { $script:LastOutput = @($script:LastOutput[($script:LastOutput.Count - 60)..($script:LastOutput.Count - 1)]) }
  return $scan
}

function Show-ScanReconcileView {
  param([string]$RootPath = '')
  if (-not $RootPath) { $RootPath = Select-DriveRoot -ViewName 'Scan & Reconcile' -ActionLabel 'Scan & Reconcile Drive' }
  if (-not $RootPath) { return }
  $script:TuiSection = 'Scan & Reconcile'
  $scan = Invoke-ScanForRoot -RootPath $RootPath -ViewName 'Scan & Reconcile'
  $planItems = @($scan.Plan)
  if ($planItems.Count -eq 0) {
    Show-PauseMessage -ViewTitle 'Scan & Reconcile' -LeftContext @("Root: $RootPath") -Message "No changes needed under $RootPath - compression already matches desired state." -Color Green
    return
  }
  if ($script:Settings.Mode -ne 'RECONCILE') {
    # Proper dry run: simulate the whole apply (existence + writable
    # probe per item) without mutating anything, then report it.
    $dryContext = @("Root: $RootPath", "Findings: $($planItems.Count)")
    $dryProgress = {
      param($pct, $status, $detailPath)
      Show-TuiProgressFrame -Title 'Scan & Reconcile' -ProgressLabel 'DRY RUN PROGRESS:' -Percent $pct -Status $status -Detail $detailPath -ContextLines $dryContext
    }
    Show-TuiProgressFrame -Title 'Scan & Reconcile' -ProgressLabel 'DRY RUN PROGRESS:' -Percent 0 -Status "Simulating $($planItems.Count) change(s) (dry run) ..." -Detail $RootPath -ContextLines $dryContext
    $dryResult = Invoke-CompactPlan -Items $planItems -ProgressCallback $dryProgress -DryRun
    if (@($dryResult.Failed).Count -gt 0) {
      $script:LastOutput += @($dryResult.Failed | ForEach-Object { "  would fail: $_" })
      if ($script:LastOutput.Count -gt 60) { $script:LastOutput = @($script:LastOutput[($script:LastOutput.Count - 60)..($script:LastOutput.Count - 1)]) }
    }
    $dryMsg = "DRY RUN complete: $($dryResult.WouldApply) change(s) would be applied."
    if (@($dryResult.Failed).Count -gt 0) { $dryMsg += " $(@($dryResult.Failed).Count) would fail (see console)." }
    $dryMsg += ' No changes made.'
    Show-PauseMessage -ViewTitle 'Scan & Reconcile' -LeftContext @("Root: $RootPath") -Message $dryMsg -Color $(if (@($dryResult.Failed).Count -eq 0) { 'Green' } else { 'Yellow' })
    return
  }

  # On-demand elevation: the scan itself is the access probe (planned
  # items carry NeedsElevation from the walk), so no separate probe pass.
  # Only prompt to elevate when flagged items exist. Declining proceeds
  # unelevated (failures are recorded in the result).
  if (-not $script:IsAdmin) {
    $needsElevation = @($planItems | Where-Object { $_.PSObject.Properties['NeedsElevation'] -and $_.NeedsElevation }).Count -gt 0
    if ($needsElevation) {
      $elevDetail = "Some of the $($planItems.Count) change(s) are in protected locations and need administrator privileges. The scan stays open; cancelling elevation continues unelevated."
      if (Read-TuiConfirmation -ViewTitle 'Scan & Reconcile' -LeftContext @("Root: $RootPath") -Prompt 'Apply protected items via elevation?' -Detail $elevDetail) {
        Show-TuiProgressFrame -Title 'Scan & Reconcile' -ProgressLabel 'RECONCILE PROGRESS:' -Percent 50 -Status 'Waiting for elevated worker (approve the UAC prompt)...' -Detail $RootPath -ContextLines @("Root: $RootPath")
        try {
          $elevWorkerProgress = {
            param($pct, $status, $detailPath)
            Show-TuiProgressFrame -Title 'Scan & Reconcile' -ProgressLabel 'RECONCILE PROGRESS:' -Percent $pct -Status "Elevated worker: $status" -Detail $detailPath -ContextLines @("Root: $RootPath", "Findings: $($planItems.Count)")
          }
          $elevResult = Invoke-ElevatedCompact -Items $planItems -EntryScriptPath (Join-Path $scriptRoot 'app.ps1') -ProgressCallback $elevWorkerProgress
          $elevMsg = "Applied $($elevResult.Applied) change(s)."
          if (@($elevResult.Failed).Count -gt 0) { $elevMsg += " $(@($elevResult.Failed).Count) failed." }
          Show-PauseMessage -ViewTitle 'Scan & Reconcile' -LeftContext @("Root: $RootPath") -Message $elevMsg -Color $(if (@($elevResult.Failed).Count -eq 0) { 'Green' } else { 'Yellow' })
        } catch {
          Show-PauseMessage -ViewTitle 'Scan & Reconcile' -LeftContext @("Root: $RootPath") -Message "Elevation cancelled or failed: $($_.Exception.Message)" -Color Yellow
        }
        return
      }
    }
  }

  # Automatic reconciliation (RECONCILE): apply every finding from the
  # measured scan (the decision engine already filtered by measured
  # benefit); progress streams to the console log.
  $applyContext = @("Root: $RootPath", "Findings: $($planItems.Count)")
  $applyProgress = {
    param($pct, $status, $detailPath)
    Show-TuiProgressFrame -Title 'Scan & Reconcile' -ProgressLabel 'RECONCILE PROGRESS:' -Percent $pct -Status $status -Detail $detailPath -ContextLines $applyContext
  }
  Show-TuiProgressFrame -Title 'Scan & Reconcile' -ProgressLabel 'RECONCILE PROGRESS:' -Percent 0 -Status "Applying $($planItems.Count) change(s) automatically ..." -Detail $RootPath -ContextLines $applyContext
  $result = Invoke-CompactPlan -Items $planItems -ProgressCallback $applyProgress
  $msg = "Applied $($result.Applied) change(s)."
  if ($result.Failed.Count -gt 0) { $msg += " $($result.Failed.Count) failed." }
  Show-PauseMessage -ViewTitle 'Scan & Reconcile' -LeftContext @("Root: $RootPath") -Message $msg -Color $(if ($result.Failed.Count -eq 0) { 'Green' } else { 'Yellow' })
}
