# ── 2. Canonical Glyph Standard ───────────────────────────────────────
Write-Host '[2] Canonical Glyph Standard' -ForegroundColor Yellow

$g = Get-TuiGlyphs
$need = @('TL', 'TR', 'BL', 'BR', 'H', 'V', 'ML', 'MR', 'BTop', 'BBottom', 'BLeft', 'BRight', 'TLq', 'TRq', 'BLq', 'BRq', 'BarFull', 'BarEmpty', 'Ptr', 'Chk', 'Unch', 'Arr', 'Dot')
foreach ($k in $need) {
    Assert-Test -Name "Glyph field present: $k" -Condition ($null -ne $g[$k] -and ([string]$g[$k]).Length -gt 0)
}
$allStrings = $true
foreach ($k in $need) { if ($g[$k] -isnot [string]) { $allStrings = $false } }
Assert-Test -Name 'All glyph values are strings (repeat-safe)' -Condition $allStrings
Assert-Test -Name 'Frame keys TL/H/V set' -Condition (($g.TL.Length -ge 1) -and ($g.H.Length -ge 1) -and ($g.V.Length -ge 1))

# ── Padding alignment: inset 1 on every element (console-correct look) ──
# Format-BoxLine inset semantics: 1 leading pad, text truncated to
# InnerW-2, right-padded to exactly InnerW.
$padLine = Format-BoxLine -Text 'Scan' -InnerW 20 -Inset 1
Assert-Test -Name 'Inset 1 pads left and keeps exact interior width' -Condition ($padLine.Length -eq 20 -and $padLine.StartsWith(' Scan') -and $padLine.EndsWith(' '))
$longLine = Format-BoxLine -Text 'abcdefghijklmnopqrstuvwxyz' -InnerW 10 -Inset 1
Assert-Test -Name 'Inset 1 truncates content to InnerW-2' -Condition ($longLine.Length -eq 10 -and $longLine.StartsWith(' ') -and $longLine[9] -eq ' ')
$flatLine = Format-BoxLine -Text 'Scan' -InnerW 20 -Inset 0
Assert-Test -Name 'Inset 0 unchanged (flush left, exact width)' -Condition ($flatLine.Length -eq 20 -and $flatLine.StartsWith('Scan'))
