# ── 1. AST Parse & PS 5.1 Compatibility ──────────────────────────────
Write-Host '[1] AST Parse & PS 5.1 Compatibility' -ForegroundColor Yellow
$psFiles = @(Get-ChildItem -Path $repoRoot -Recurse -Include '*.ps1', '*.psm1' -File | Where-Object { $_.FullName -notmatch '\\backup\\' })
Assert-Test -Name "Discovered PowerShell source files ($($psFiles.Count) files)" -Condition ($psFiles.Count -ge 5)

foreach ($f in $psFiles) {
    $tokens = $null
    $errors = $null
    $null = [System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tokens, [ref]$errors)
    $rel = $f.FullName.Substring($repoRoot.Length).TrimStart('\')
    $errMsg = if ($errors -and $errors.Count -gt 0) { ($errors | ForEach-Object { $_.Message }) -join '; ' } else { '' }
    Assert-Test -Name "AST parse clean: $rel" -Condition ($null -eq $errors -or $errors.Count -eq 0) -Detail $errMsg

    $ps7OnlyTokens = @($tokens | Where-Object { $_.Kind -in @('AndAnd', 'OrOr', 'QuestionQuestion', 'QuestionQuestionEquals') })
    Assert-Test -Name "No PS7-only operators: $rel" -Condition ($ps7OnlyTokens.Count -eq 0) -Detail "Found $($ps7OnlyTokens.Count) PS7-only token(s)"
}
