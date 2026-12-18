# ── 3. Engine Scan (isolated temp tree) ───────────────────────────────
Write-Host '[3] Engine Scan Decision' -ForegroundColor Yellow

# Engine/config expect the entry-scope variables the entry script provides.
$Apply = $false
$KeepMinMB = 0.001
$MaxRatio = 0.85
$KeepDirs = @('node_modules')
$Root = 'D:\'
$AlwaysCompressPaths = @('*\node_modules\*')
$AlwaysDecompressPaths = @()
$AlwaysDecompressExt = @('.png', '.jpg', '.zip')
# Pin config resolution to a nonexistent ini: the real config\app.ini
# (the user's live profile choices) must never leak into this suite.
$scriptRoot = Join-Path ([IO.Path]::GetTempPath()) ("comp-isolated-config-" + $PID)
. (Join-Path $repoRoot 'src\Core\config.ps1')
. (Join-Path $repoRoot 'src\Core\engine.ps1')

$scratch = Join-Path ([IO.Path]::GetTempPath()) ("comp-engine-test-" + $PID)
try {
    New-Item -ItemType Directory -Path (Join-Path $scratch 'node_modules') -Force | Out-Null
    $text = ('hello world this compresses very well. ' * 5000)
    [IO.File]::WriteAllText((Join-Path $scratch 'notes.txt'), $text)
    [IO.File]::WriteAllText((Join-Path $scratch 'node_modules\pkg.txt'), $text)
    $png = New-Object byte[] 4096
    [Random]::new(42).NextBytes($png)
    [IO.File]::WriteAllBytes((Join-Path $scratch 'img.png'), $png)

    $scan = Invoke-CompressionScan -RootPath $scratch -DriveUsedBytes 0
    Assert-Test -Name "Scan finds files (Scanned=$($scan.Scanned))" -Condition ($scan.Scanned -ge 3)
    $notesItem = @($scan.Plan | Where-Object { $_.Path -like '*notes.txt' })[0]
    Assert-Test -Name 'Scan flags planned items with access probe (NeedsElevation=$false on writable scratch)' -Condition ($null -ne $notesItem -and $null -ne $notesItem.PSObject.Properties['NeedsElevation'] -and -not $notesItem.NeedsElevation -and $scan.NeedsElevation -eq 0)
    $script:IsAdmin = $true
    $scanElevated = Invoke-CompressionScan -RootPath $scratch -DriveUsedBytes 0
    Assert-Test -Name 'Elevated scan skips access probe (NeedsElevation=0)' -Condition ($scanElevated.NeedsElevation -eq 0 -and @($scan.Plan).Count -eq @($scanElevated.Plan).Count)
    $script:IsAdmin = $false
    $dec = Get-FileDecision -File (Get-Item -LiteralPath (Join-Path $scratch 'img.png'))
    Assert-Test -Name 'Known-ext .png decision is decompress/known-ext' -Condition ($dec.Action -eq 'decompress' -and $dec.Source -eq 'known-ext')
    Assert-Test -Name 'Decision stats recorded' -Condition ($null -ne $scan.Stats -and $scan.Stats.Keys.Count -ge 1)
} finally {
    if (Test-Path -LiteralPath $scratch) { Remove-Item -LiteralPath $scratch -Recurse -Force }
}
