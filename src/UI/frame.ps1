# frame.ps1 — three-pane TUI primitives shared with HELIX Electron Build Manager
# (glyphs, layout, framed boxes/bars, content-only diff updates, progress
# formatting, maximize + size-stability wait). Dot-sourced by entry.


function Get-TuiGlyphs {
    # Canonical HELIX TUI glyph standard (source: windows-* Theme.psm1):
    # UTF-8 rounded set, OEM block-element set, ASCII fallback. All values
    # are STRINGS so border repeats use string operators. TL/H/V are the
    # frame-box keys (rounded set); the full field set (BTop/Ptr/Chk/...)
    # is included so any consumer works.
    $cp = 0
    try { $cp = [Console]::OutputEncoding.CodePage } catch { }
    if ($cp -eq 65001) {
        return @{
            TL = [string][char]0x256D; TR = [string][char]0x256E; BL = [string][char]0x2570; BR = [string][char]0x256F
            H  = [string][char]0x2500; V  = [string][char]0x2502
            ML = [string][char]0x251C; MR = [string][char]0x2524
            BTop = [string][char]0x2500; BBottom = [string][char]0x2500; BLeft = [string][char]0x2502; BRight = [string][char]0x2502
            TLq = [string][char]0x256D; TRq = [string][char]0x256E; BLq = [string][char]0x2570; BRq = [string][char]0x256F
            BarFull = [string][char]0x2588; BarEmpty = [string][char]0x2591
            Ptr = [string][char]0x25B8; Chk = [string][char]0x25A0; Unch = [string][char]0x25A1
            Arr = [string][char]0x2192; Dot = [string][char]0x2022
        }
    }
    if ($cp -in @(437, 720, 737, 775, 850, 852, 855, 857, 858, 860, 861, 862, 863, 864, 865, 866, 869)) {
        return @{
            TL = [string][char]0x259B; TR = [string][char]0x259C; BL = [string][char]0x2599; BR = [string][char]0x259F
            H  = [string][char]0x2580; V  = [string][char]0x258C
            ML = [string][char]0x258C; MR = [string][char]0x2590
            BTop = [string][char]0x2580; BBottom = [string][char]0x2584; BLeft = [string][char]0x258C; BRight = [string][char]0x2590
            TLq = [string][char]0x259B; TRq = [string][char]0x259C; BLq = [string][char]0x2599; BRq = [string][char]0x259F
            BarFull = [string][char]0x2588; BarEmpty = [string][char]0x2591
            Ptr = [string][char]0x25BA; Chk = [string][char]0x25A0; Unch = ' '
            Arr = [string][char]0x2192; Dot = [string][char]0x2022
        }
    }
    return @{
        TL = '+'; TR = '+'; BL = '+'; BR = '+'; H = '-'; V = '|'
        ML = '+'; MR = '+'
        BTop = '-'; BBottom = '-'; BLeft = '|'; BRight = '|'
        TLq = '+'; TRq = '+'; BLq = '+'; BRq = '+'
        BarFull = '#'; BarEmpty = '.'
        Ptr = '>'; Chk = 'x'; Unch = ' '
        Arr = '->'; Dot = '*'
    }
}
function Get-TuiSize {
    $w = 100; $h = 30
    try {
        if ([Console]::WindowWidth -gt 0) { $w = [Console]::WindowWidth }
        if ([Console]::WindowHeight -gt 0) { $h = [Console]::WindowHeight }
    } catch { }
    return [pscustomobject]@{ Width = $w; Height = $h }
}

function Truncate-Line {
    param([string]$Text, [int]$Max)
    if ($Max -lt 1) { return '' }
    if ($Text.Length -le $Max) { return $Text }
    if ($Max -le 3) { return $Text.Substring(0, $Max) }
    return $Text.Substring(0, $Max - 3) + '...'
}

function Write-FrameBox {
    param(
        [string]$Title,
        [string[]]$Lines,
        [int]$Width,
        [int]$Height,
        [int]$Left,
        [int]$TopRow = 3,
        [hashtable]$Glyphs,
        [ConsoleColor]$BorderColor,
        [int]$Inset = 0,
        [switch]$Colorize
    )
    $innerW = [Math]::Max(1, $Width - 2)
    $bottom = $Glyphs.BL + ($Glyphs.H * $innerW) + $Glyphs.BR
    $cursorLine = [Math]::Min($Lines.Count, [Math]::Max(0, $Height - 2))
    Write-FrameBoxTop -Title $Title -Width $Width -Left $Left -TopRow $TopRow -Glyphs $Glyphs -BorderColor $BorderColor
    for ($r = 0; $r -lt $cursorLine; $r++) {
        [Console]::SetCursorPosition($Left, $TopRow + 1 + $r)
        Write-Host "$($Glyphs.V)" -ForegroundColor $BorderColor -NoNewline
        if ($Colorize) {
            Write-ColorizedRow -Text ([string]$Lines[$r]) -InnerW $innerW -Inset $Inset
        } else {
            $content = Format-BoxLine -Text ([string]$Lines[$r]) -InnerW $innerW -Inset $Inset
            Write-Host $content -NoNewline
        }
        Write-Host "$($Glyphs.V)" -ForegroundColor $BorderColor -NoNewline
    }
    for ($r = $cursorLine; $r -lt $Height - 2; $r++) {
        [Console]::SetCursorPosition($Left, $TopRow + 1 + $r)
        Write-Host "$($Glyphs.V)" -ForegroundColor $BorderColor -NoNewline
        Write-Host (' ' * $innerW) -NoNewline
        Write-Host "$($Glyphs.V)" -ForegroundColor $BorderColor -NoNewline
    }
    [Console]::SetCursorPosition($Left, $TopRow + $Height - 1)
    Write-Host $bottom -ForegroundColor $BorderColor -NoNewline
}

function Write-FrameBoxTop {
    param(
        [string]$Title,
        [int]$Width,
        [int]$Left,
        [int]$TopRow = 3,
        [hashtable]$Glyphs,
        [ConsoleColor]$BorderColor
    )
    # Top border + title overlay only. Used by Write-FrameBox (full draw)
    # and by the run poll to repair rows overwritten by a child process
    # writing progress directly to the host console (Compress-Archive's
    # Write-Progress bypasses redirected logs — see installer.mjs
    # stdio:'inherit'); rewriting identical cells is invisible.
    $innerW = [Math]::Max(1, $Width - 2)
    $top = $Glyphs.TL + ($Glyphs.H * $innerW) + $Glyphs.TR
    [Console]::SetCursorPosition($Left, $TopRow)
    Write-Host $top -ForegroundColor $BorderColor -NoNewline
    if ($Title) {
        [Console]::SetCursorPosition($Left + 2, $TopRow)
        Write-Host " $Title " -ForegroundColor $BorderColor -NoNewline
    }
}

function Get-PaneLayout {
    param([int]$TermHeight)
    # Rows: 0-2 framed title bar, 3.. upper panes, 1 blank, console
    # pane, framed bottom bar at Height-4..Height-2, last row blank
    # (writing the final screen cell scrolls the viewport).
    $consoleH = [Math]::Min(12, [Math]::Max(5, [int]($TermHeight / 4)))
    $upperH = $TermHeight - 8 - $consoleH
    if ($upperH -lt 6) { $upperH = 6; $consoleH = [Math]::Max(4, $TermHeight - 14) }
    return [pscustomobject]@{ UpperH = $upperH; ConsoleH = $consoleH; ConsoleTop = 3 + $upperH + 1 }
}

function Write-ConsolePane {
    param(
        [string[]]$Lines,
        [int]$Width,
        [int]$Top,
        [int]$Height,
        [string]$Title,
        [hashtable]$Glyphs,
        [int]$Inset = 1,
        [int]$Left = 0,
        [switch]$Colorize
    )
    $inner = [Math]::Max(1, $Height - 2)
    $tail = @()
    if ($Lines -and $Lines.Count -gt 0) {
        $start = [Math]::Max(0, $Lines.Count - $inner)
        $tail = @($Lines[$start..($Lines.Count - 1)])
    }
    if ($tail.Count -eq 0) { $tail = @('(no output yet — run an action)') }
    Write-FrameBox -Title $Title -Lines $tail -Width $Width -Height $Height -Left $Left -TopRow $Top -Glyphs $Glyphs -BorderColor ([ConsoleColor]::DarkGray) -Inset $Inset -Colorize:$Colorize
}

function Write-BottomBar {
    param(
        [string]$LeftText,
        [string]$RightText,
        [int]$Width,
        [int]$Height,
        [hashtable]$Glyphs,
        [int]$Left = 0
    )
    # Framed hint bar mirroring the title bar: top border at
    # Height-4, text at Height-3, bottom border at Height-2.
    # The last row stays blank — writing the final screen cell
    # scrolls the viewport and shifts the whole frame.
    $innerW = [Math]::Max(1, $Width - 2)
    $border = $Glyphs.H * $innerW
    [Console]::SetCursorPosition($Left, $Height - 4)
    Write-Host "$($Glyphs.TL)$border$($Glyphs.TR)" -ForegroundColor Cyan -NoNewline
    $textW = [Math]::Max(1, $innerW - 2)
    $leftTextPart = Truncate-Line -Text $LeftText -Max ([Math]::Max(1, $textW - $RightText.Length - 1))
    $barText = ' ' + $leftTextPart + (' ' * [Math]::Max(0, $textW - $leftTextPart.Length - $RightText.Length)) + $RightText + ' '
    [Console]::SetCursorPosition($Left, $Height - 3)
    Write-Host "$($Glyphs.V)" -ForegroundColor Cyan -NoNewline
    Write-Host $barText -ForegroundColor Gray -NoNewline
    Write-Host "$($Glyphs.V)" -ForegroundColor Cyan -NoNewline
    [Console]::SetCursorPosition($Left, $Height - 2)
    Write-Host "$($Glyphs.BL)$border$($Glyphs.BR)" -ForegroundColor Cyan -NoNewline
}

function Update-BottomBarText {
    param(
        [string]$LeftText,
        [string]$RightText,
        [int]$Width,
        [int]$Height,
        [int]$Left = 0
    )
    # Interior-only update of the bottom bar text row (borders untouched).
    $innerW = [Math]::Max(1, $Width - 2)
    $textW = [Math]::Max(1, $innerW - 2)
    $leftTextPart = Truncate-Line -Text $LeftText -Max ([Math]::Max(1, $textW - $RightText.Length - 1))
    $barText = ' ' + $leftTextPart + (' ' * [Math]::Max(0, $textW - $leftTextPart.Length - $RightText.Length)) + $RightText + ' '
    try {
        [Console]::SetCursorPosition($Left + 1, $Height - 3)
        Write-Host $barText -NoNewline
    } catch { }
}

# ── Content-only refresh ───────────────────────────────────────────────────────
# Frames (title/pane/console/bottom bars) are drawn ONCE per view+size by the
# entry loop; navigation and streaming then rewrite only interior rows that
# changed (see Update-BoxContent). Borders/titles are never redrawn on nav.
# Padding: Format-BoxLine is the single place interior text is inset from the
# borders; Write-FrameBox (full draw) and Update-BoxContent (diff update)
# both go through it so the two paths can never disagree.

function Get-DisplayedRows {
    param([string[]]$Lines, [int]$InnerH, [string]$Mode, [string]$Placeholder)
    if ($Lines -is [string]) { $Lines = @($Lines) }
    if ($InnerH -lt 1) { return @() }
    if (-not $Lines -or $Lines.Count -eq 0) {
        if ($Placeholder) { return @($Placeholder) }
        return @()
    }
    if ($Mode -eq 'End') {
        $start = [Math]::Max(0, $Lines.Count - $InnerH)
        return @($Lines[$start..($Lines.Count - 1)] | Select-Object -First $InnerH)
    }
    return @($Lines | Select-Object -First $InnerH)
}

function Update-BoxContent {
    param(
        [string[]]$Lines,
        [int]$Width,
        [int]$TopRow,
        [int]$Height,
        [int]$Left,
        [string]$Mode = 'Start',
        [string]$Placeholder = '',
        [string[]]$PrevLines,
        [int]$Inset = 0,
        [switch]$Colorize
    )
    # Rewrite only changed interior rows; borders are NEVER touched
    # (writes start at Left+1 and span exactly the interior width).
    # Returns displayed rows for $PrevLines. Formatting goes through
    # Format-BoxLine — the same code the full-draw path uses — so a
    # diff update can never disagree with the frame it updates.
    $innerW = [Math]::Max(1, $Width - 2)
    $innerH = [Math]::Max(0, $Height - 2)
    $displayed = @(Get-DisplayedRows -Lines $Lines -InnerH $innerH -Mode $Mode -Placeholder $Placeholder)
    for ($r = 0; $r -lt $innerH; $r++) {
        $desired = ''
        if ($r -lt $displayed.Count) { $desired = [string]$displayed[$r] }
        $prev = ''
        if ($PrevLines -and $r -lt $PrevLines.Count) { $prev = [string]$PrevLines[$r] }
        if ($desired -ne $prev) {
            try {
                [Console]::SetCursorPosition($Left + 1, $TopRow + 1 + $r)
                if ($Colorize) {
                    Write-ColorizedRow -Text $desired -InnerW $innerW -Inset $Inset
                } else {
                    $formatted = Format-BoxLine -Text $desired -InnerW $innerW -Inset $Inset
                    Write-Host $formatted -NoNewline
                }
            } catch { }
        }
    }
    return $displayed
}

function Format-BoxLine {
    param([string]$Text, [int]$InnerW, [int]$Inset = 0)
    # Pure formatting (unit-testable headless): text truncated to the
    # interior minus the inset on BOTH sides, left-padded with Inset
    # spaces and right-padded to the full interior width. Result length
    # is exactly $InnerW (when $InnerW >= 1).
    if ($InnerW -lt 1) { return '' }
    $inset = [Math]::Max(0, [Math]::Min($Inset, [Math]::Max(0, $InnerW - 1)))
    $avail = [Math]::Max(1, $InnerW - (2 * $inset))
    $content = Truncate-Line -Text $Text -Max $avail
    $leftPad = ' ' * $inset
    $rightPad = ' ' * [Math]::Max(0, $InnerW - $inset - $content.Length)
    return ($leftPad + $content + $rightPad)
}

function Get-ColorSegments {
    param([string]$Text)
    # Pure syntax classification for pane lines. Returns segments
    # @{Text; Color} whose concatenation is EXACTLY $Text (invariant
    # the renderers rely on). Color $null = console default.
    # Classes (first match wins): dim placeholders, error, warn,
    # success, progress, stage header; segment highlights: menu
    # cursor, [scope] prefix/suffix, label:, READY/MISSING, -> path.
    if ($null -eq $Text) { $Text = '' }
    $none = $null
    $trimmed = $Text.Trim()
    if ($trimmed -eq '') { return ,@(@{ Text = $Text; Color = $none }) }
    $base = $none
    if ($trimmed.StartsWith('(') -and ($trimmed -like '*no output yet*' -or $trimmed -like '*output tail*')) { $base = [ConsoleColor]::DarkGray }
    elseif ($Text -match '(?i)\b(error|failed|failure|exception|aborting)\b' -or $trimmed.StartsWith('x ')) { $base = [ConsoleColor]::Red }
    elseif ($Text -match '(?i)\bwarn(ing)?\b') { $base = [ConsoleColor]::Yellow }
    elseif ($Text -match '✓' -or $Text -match '(?i)\b(pass|passed|success|succeeded)\b' -or $Text -match '\bOK\b') { $base = [ConsoleColor]::Green }
    elseif ($Text -match '(?i)creation is in progress' -or $Text -match '(?i)\bin progress\b' -or $Text -match '^\[[^\]]{10,}\]\s*$') { $base = [ConsoleColor]::DarkCyan }
    elseif (($trimmed.StartsWith('—') -or $trimmed.StartsWith('--')) -and $Text -match '\[[^\]]+:[^\]]+\]\s*$') { $base = [ConsoleColor]::Yellow }
    # '*log:' labels (Full log:/Error log:) are OUR detail lines, not
    # errors — the keyword rules above would paint 'Error log:' red.
    # Demote to label treatment (cyan label, default value).
    $mEarlyLabel = [regex]::Match($Text, '^([A-Za-z][^:]{0,24}:)(\s*)(.*)$')
    if ($mEarlyLabel.Success -and $mEarlyLabel.Groups[1].Value.TrimEnd(':') -match '(?i)log$') { $base = $none }

    # Menu cursor marker on the selected row.
    if ($Text.StartsWith('> ') -and $null -eq $base) {
        return ,@(@{ Text = $Text.Substring(0, 2); Color = [ConsoleColor]::Cyan }, @{ Text = $Text.Substring(2); Color = $none })
    }
    # [scope] suffix (stage headers): scope in Cyan over the base color.
    $mSuffix = [regex]::Match($Text, '\s(\[[^\]]+\])\s*$')
    if ($mSuffix.Success -and $null -ne $base) {
        $main = $Text.Substring(0, $mSuffix.Index)
        return ,@(@{ Text = $main; Color = $base }, @{ Text = $Text.Substring($mSuffix.Index); Color = [ConsoleColor]::Cyan })
    }
    # [scope] prefix: scope in Cyan, remainder in base color.
    $mPrefix = [regex]::Match($Text, '^(\[[^\]]+\]\s*)')
    if ($mPrefix.Success) {
        $rest = $Text.Substring($mPrefix.Length)
        $segs = @(@{ Text = $mPrefix.Value; Color = [ConsoleColor]::Cyan })
        if ($rest.Length -gt 0) { $segs += @{ Text = $rest; Color = $base } }
        return ,$segs
    }
    if ($null -eq $base) {
        # Label: "Version: 0.6.0" -> label Cyan; READY green / MISSING red in value.
        $mLabel = [regex]::Match($Text, '^([A-Za-z][^:]{0,24}:)(\s*)(.*)$')
        if ($mLabel.Success -and $mLabel.Groups[3].Value.Trim() -ne '') {
            $segs = @(@{ Text = $mLabel.Groups[1].Value + $mLabel.Groups[2].Value; Color = [ConsoleColor]::Cyan })
            $val = $mLabel.Groups[3].Value
            $mReady = [regex]::Match($val, '\b(READY|MISSING)\b')
            if ($mReady.Success) {
                if ($mReady.Index -gt 0) { $segs += @{ Text = $val.Substring(0, $mReady.Index); Color = $none } }
                $rc = if ($mReady.Value -eq 'READY') { [ConsoleColor]::Green } else { [ConsoleColor]::Red }
                $segs += @{ Text = $mReady.Value; Color = $rc }
                $tail = $val.Substring($mReady.Index + $mReady.Length)
                if ($tail.Length -gt 0) { $segs += @{ Text = $tail; Color = $none } }
            } else {
                $segs += @{ Text = $val; Color = $none }
            }
            return ,$segs
        }
        # Step arrow: path after ' -> ' in DarkCyan.
        $arrowIdx = $Text.IndexOf(' -> ')
        if ($arrowIdx -ge 0) {
            return ,@(@{ Text = $Text.Substring(0, $arrowIdx + 4); Color = $none }, @{ Text = $Text.Substring($arrowIdx + 4); Color = [ConsoleColor]::DarkCyan })
        }
    }
    return ,@(@{ Text = $Text; Color = $base })
}

function Limit-ColorSegments {
    param([object[]]$Segments, [int]$Max)
    # Truncate segments to $Max visible chars with the same '...'
    # convention as Truncate-Line. Pure/testable.
    if ($Max -lt 1) { return ,@() }
    $total = 0
    foreach ($s in $Segments) { $total += ([string]$s.Text).Length }
    if ($total -le $Max) { return ,@($Segments) }
    if ($Max -le 3) {
        $out = @(); $left = $Max
        foreach ($s in $Segments) {
            if ($left -le 0) { break }
            $t = [string]$s.Text
            if ($t.Length -gt $left) { $t = $t.Substring(0, $left) }
            if ($t.Length -gt 0) { $out += @{ Text = $t; Color = $s.Color }; $left -= $t.Length }
        }
        return ,$out
    }
    $budget = $Max - 3
    $out = @(); $lastColor = $null
    foreach ($s in $Segments) {
        if ($budget -le 0) { break }
        $t = [string]$s.Text
        if ($t.Length -gt $budget) { $t = $t.Substring(0, $budget) }
        if ($t.Length -gt 0) { $out += @{ Text = $t; Color = $s.Color }; $lastColor = $s.Color; $budget -= $t.Length }
    }
    $out += @{ Text = '...'; Color = $lastColor }
    return ,$out
}

function Write-ColorizedRow {
    param([string]$Text, [int]$InnerW, [int]$Inset = 0)
    # Write one interior row: inset + colorized segments + right pad,
    # exactly $InnerW visible cells (same geometry as Format-BoxLine).
    if ($InnerW -lt 1) { return }
    $inset = [Math]::Max(0, [Math]::Min($Inset, [Math]::Max(0, $InnerW - 1)))
    $avail = [Math]::Max(1, $InnerW - (2 * $inset))
    if ($inset -gt 0) { Write-Host (' ' * $inset) -NoNewline }
    $allSegs = Get-ColorSegments -Text $Text
    $segs = Limit-ColorSegments -Segments $allSegs -Max $avail
    $written = 0
    foreach ($s in $segs) {
        $t = [string]$s.Text
        if ($t.Length -eq 0) { continue }
        if ($null -eq $s.Color) { Write-Host $t -NoNewline } else { Write-Host $t -ForegroundColor ([ConsoleColor]$s.Color) -NoNewline }
        $written += $t.Length
    }
    $pad = [Math]::Max(0, $InnerW - $inset - $written)
    if ($pad -gt 0) { Write-Host (' ' * $pad) -NoNewline }
}

function Select-DisplayLines {
    param([string[]]$Lines)
    # Console denoising (display layer only; full raw logs are retained
    # on disk — see entry LastLogPath). Strips ANSI escapes, drops
    # host-progress lines and rolldown PLUGIN_TIMINGS tables, collapses
    # blank runs, dedupes consecutive identical lines.
    if ($Lines -is [string]) { $Lines = @($Lines) }
    $out = @()
    $prevBlank = $true
    $prevLine = $null
    $inTimings = $false
    foreach ($raw in @($Lines)) {
        $line = [regex]::Replace([string]$raw, "$([char]27)\[[0-9;]*[A-Za-z]", '')
        $line = $line.TrimEnd("`r")
        $t = $line.Trim()
        if ($t -eq '') {
            # Blank lines occur INSIDE the plugin-timings block; they
            # must not exit it (only a stage/scope line or EOF does).
            if ($inTimings) { $prevBlank = $true; continue }
            if (-not $prevBlank -and $out.Count -gt 0) { $out += '' }
            $prevBlank = $true
            continue
        }
        $prevBlank = $false
        if ($t -match '^\[PLUGIN_TIMINGS\]') { $inTimings = $true; continue }
        if ($inTimings) {
            # Timings block is contiguous noise until a blank line
            # (handled above) or the next app stage/scope line.
            if ($t -match '^(—|\[build:|\[check:|\[dev:|\[clean:|\[sign:|Learn more at https://rolldown\.rs)') { $inTimings = $false }
            else { continue }
        }
        # Timings footer/table rows dropped unconditionally too: a
        # tail-truncated window can start mid-block without the header.
        if ($t -match '^A "-" means calls of that hook') { continue }
        if ($t -match '^To see how much CPU time that hook uses') { continue }
        if ($t -match '^Learn more at https://rolldown\.rs') { $inTimings = $false; continue }
        if ($t -match '^total\s+%build\b') { $inTimings = $true; continue }
        if ($t -match '(?i)creation is in progress') { continue }
        if ($t -match '^\[[#oO>\-\. ]{10,}\]\s*$') { continue }
        if ($null -ne $prevLine -and $line -ceq $prevLine) { continue }
        $out += $line
        $prevLine = $line
    }
    while ($out.Count -gt 0 -and $out[$out.Count - 1] -eq '') { $out = @($out[0..($out.Count - 2)]) }
    return $out
}

function Get-ProgressState {
    param([string[]]$RawLines, [string[]]$DisplayLines)
    # Extract a progress tracker from the RAW stream: explicit 'NN%'
    # (not decimal/plugin-timing percents) or a bracket bar line.
    # Activity falls back to 'creation is in progress...' text, else
    # the last displayed line. Percent -1 = unknown (indeterminate).
    $percent = -1
    $activity = ''
    if ($RawLines -is [string]) { $RawLines = @($RawLines) }
    for ($i = @($RawLines).Count - 1; $i -ge 0; $i--) {
        $t = ([string]$RawLines[$i]).Trim()
        if ($t -eq '') { continue }
        if ($percent -lt 0 -and $t -notmatch 'PLUGIN_TIMINGS') {
            $mPct = [regex]::Match($t, '(?<![\d.])(\d{1,3})\s*%')
            if ($mPct.Success) {
                $v = [int]$mPct.Groups[1].Value
                if ($v -le 100) { $percent = $v }
            }
            if ($percent -lt 0) {
                $mBar = [regex]::Match($t, '^\[([#oO>\-\. ]{10,})\]\s*$')
                if ($mBar.Success) {
                    $inner = $mBar.Groups[1].Value
                    $filled = ([regex]::Matches($inner, '[#oO>]')).Count
                    if ($inner.Length -gt 0) { $percent = [int][Math]::Round(100.0 * $filled / $inner.Length) }
                }
            }
            if ($percent -ge 0 -and $activity -eq '' -and $t -notmatch '^\[[^\]]+\]\s*$') { $activity = $t }
        }
        if ($activity -eq '' -and $t -match '(?i)creation is in progress') { $activity = $t }
        if ($percent -ge 0 -and $activity -ne '') { break }
    }
    if ($activity -eq '' -and $DisplayLines) {
        for ($i = @($DisplayLines).Count - 1; $i -ge 0; $i--) {
            $t = ([string]$DisplayLines[$i]).Trim()
            if ($t -ne '') { $activity = $t; break }
        }
    }
    return [pscustomobject]@{ Percent = $percent; Activity = $activity }
}

function Format-ProgressLines {
    param([int]$Percent, [string]$Activity, [int]$ElapsedSec, [int]$Width)
    # Render the details-pane progress block (1-2 lines). Determinate
    # when a real percent was parsed; otherwise an indeterminate
    # moving marker with elapsed seconds (never a fake percent —
    # the long Compress-Archive/NSIS steps emit no machine-readable
    # percent into the redirected logs; evidence: installer.mjs
    # spawns powershell with stdio:'inherit' and its Write-Progress
    # host rendering bypasses the log files entirely).
    if ($Width -lt 10) { $Width = 10 }
    $barW = [Math]::Max(8, [Math]::Min(20, $Width - 15))
    if ($Percent -ge 0) {
        if ($Percent -gt 100) { $Percent = 100 }
        $filled = [int][Math]::Round($barW * $Percent / 100.0)
        $bar = '[' + ('█' * $filled) + ('░' * ($barW - $filled)) + ']'
        $line1 = "Progress: $bar $Percent%"
    } else {
        $pos = if ($ElapsedSec -ge 0) { $ElapsedSec % $barW } else { 0 }
        $chars = ''
        for ($i = 0; $i -lt $barW; $i++) { $chars += if ($i -eq $pos) { '█' } else { '░' } }
        $line1 = "Progress: [$chars] ${ElapsedSec}s"
    }
    $lines = @((Truncate-Line -Text $line1 -Max $Width))
    if ($Activity -and $Activity.Trim() -ne '') {
        $lines += (Truncate-Line -Text ('  ' + $Activity.Trim()) -Max $Width)
    }
    return $lines
}

function Wrap-TextLines {
    param(
        [string[]]$Lines,
        [int]$Width,
        [string]$Indent = '    '
    )
    # Word-wrap each line to $Width (greedy; over-long words hard-split).
    # Continuation lines carry $Indent (counted in the width). Blank
    # lines pass through. Pure/testable; used for the DETAILS pane so
    # long lines wrap instead of clipping with '...' (see Format-BoxLine).
    if ($Width -lt 5) { return @($Lines) }
    if ($Lines -is [string]) { $Lines = @($Lines) }
    $restAvail = [Math]::Max(1, $Width - $Indent.Length)
    $out = @()
    foreach ($raw in @($Lines)) {
        $line = [string]$raw
        if ($line.Trim() -eq '') { $out += ''; continue }
        if ($line.Length -le $Width -and -not $line.Contains("`t")) { $out += $line; continue }
        $words = @($line -split ' +' | Where-Object { $_ -ne '' })
        $cur = ''
        $first = $true
        foreach ($wordIn in $words) {
            $word = [string]$wordIn
            $limit = if ($first) { $Width } else { $restAvail }
            $prefix = if ($first) { '' } else { $Indent }
            if ($cur -eq '') {
                while ($word.Length -gt $limit) {
                    $out += ($prefix + $word.Substring(0, $limit))
                    $word = $word.Substring($limit)
                    $first = $false; $prefix = $Indent; $limit = $restAvail
                }
                $cur = $word
            } elseif (($cur.Length + 1 + $word.Length) -le $limit) {
                $cur = $cur + ' ' + $word
            } else {
                $out += ($prefix + $cur)
                $first = $false; $prefix = $Indent; $limit = $restAvail
                while ($word.Length -gt $limit) {
                    $out += ($prefix + $word.Substring(0, $limit))
                    $word = $word.Substring($limit)
                }
                $cur = $word
            }
        }
        if ($cur -ne '') {
            $finalPrefix = if ($first) { '' } else { $Indent }
            $out += ($finalPrefix + $cur)
        }
    }
    return $out
}

function Set-TuiMaximized {
    # Open maximized: layout re-reads the terminal size, so maximizing
    # here makes all panes fit the display. Windows only (dev-box
    # launcher); elsewhere a no-op. NOTE: the resize lands ASYNC — the
    # caller must wait for the size to settle (Wait-TuiSizeStable)
    # before drawing any frame, or the first frame is drawn at the
    # small opening size and cached as if it were final.
    try {
        if ($env:OS -ne 'Windows_NT') { return }
        if (-not ([System.Management.Automation.PSTypeName]'HelixTui.Win32').Type) {
            Add-Type -Namespace HelixTui -Name Win32 -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool ShowWindow(System.IntPtr hWnd, int nCmdShow);
[DllImport("kernel32.dll")] public static extern System.IntPtr GetConsoleWindow();
'@
        }
        $hwnd = [HelixTui.Win32]::GetConsoleWindow()
        if ($hwnd -ne [System.IntPtr]::Zero) { [void][HelixTui.Win32]::ShowWindow($hwnd, 3) }
    } catch { }
}

function Wait-TuiSizeStable {
    param([int]$TimeoutMs = 2500, [int]$QuietPolls = 3, [int]$PollMs = 80)
    # Poll the terminal size until it stops changing (post-maximize /
    # post-resize settle) or the timeout elapses. Returns the final size.
    # The FIRST frame must only be drawn at a settled size; a resize
    # afterwards invalidates the cached frame and forces one full redraw.
    $last = Get-TuiSize
    $quiet = 0
    $elapsed = 0
    while ($elapsed -lt $TimeoutMs -and $quiet -lt $QuietPolls) {
        Start-Sleep -Milliseconds $PollMs
        $elapsed += $PollMs
        $now = Get-TuiSize
        if ($now.Width -eq $last.Width -and $now.Height -eq $last.Height) { $quiet++ } else { $quiet = 0; $last = $now }
    }
    return $last
}

function Write-TitleBar {
    param(
        [string]$Text,
        [string]$RightText,
        [int]$Width,
        [hashtable]$Glyphs,
        [int]$Left = 0
    )
    # Framed three-row title bar (top border / text / bottom border).
    # All writes are -NoNewline at absolute rows: a full-width line
    # ending in a newline scrolls the console by one row.
    $innerW = [Math]::Max(1, $Width - 2)
    $border = $Glyphs.H * $innerW
    [Console]::SetCursorPosition($Left, 0)
    Write-Host "$($Glyphs.TL)$border$($Glyphs.TR)" -ForegroundColor Cyan -NoNewline
    $textW = [Math]::Max(1, $innerW - 2)
    $leftTextPart = Truncate-Line -Text $Text -Max ([Math]::Max(1, $textW - $RightText.Length - 1))
    $barText = ' ' + $leftTextPart + (' ' * [Math]::Max(0, $textW - $leftTextPart.Length - $RightText.Length)) + $RightText + ' '
    [Console]::SetCursorPosition($Left, 1)
    Write-Host "$($Glyphs.V)" -ForegroundColor Cyan -NoNewline
    Write-Host $barText -ForegroundColor Cyan -NoNewline
    Write-Host "$($Glyphs.V)" -ForegroundColor Cyan -NoNewline
    [Console]::SetCursorPosition($Left, 2)
    Write-Host "$($Glyphs.BL)$border$($Glyphs.BR)" -ForegroundColor Cyan -NoNewline
}

# Left-truncation helper (list paths keep their tail visible).
function Format-TruncatedText {
  param([string]$Text = '', [int]$MaxLength = 40, [switch]$FromLeft)
  if ([string]::IsNullOrEmpty($Text)) { return '' }
  if ($MaxLength -le 3) { return $Text.Substring(0, [Math]::Min($MaxLength, $Text.Length)) }
  if ($Text.Length -le $MaxLength) { return $Text }
  if ($FromLeft) { return '...' + $Text.Substring($Text.Length - ($MaxLength - 3)) }
  return $Text.Substring(0, $MaxLength - 3) + '...'
}
