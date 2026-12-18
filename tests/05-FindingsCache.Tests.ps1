# ── 5. Findings Cache (resume + smart staleness) ─────────────────────
Write-Host '[5] Findings Cache Resume & Staleness' -ForegroundColor Yellow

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

$scratch = Join-Path ([IO.Path]::GetTempPath()) ("comp-cache-test-" + $PID)
$cacheFile = Join-Path $scratch 'findings.json'
$helperText = ('hello world this compresses very well. ' * 5000)
try {
    New-Item -ItemType Directory -Path (Join-Path $scratch 'node_modules') -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $scratch 'notes.txt'), $helperText)
    [IO.File]::WriteAllText((Join-Path $scratch 'node_modules\pkg.txt'), $helperText)
    $png = New-Object byte[] 4096
    [Random]::new(42).NextBytes($png)
    [IO.File]::WriteAllBytes((Join-Path $scratch 'img.png'), $png)

    # Cold run: full scan, cache written, plan recorded for parity checks.
    $scan1 = Invoke-CompressionScan -RootPath $scratch -DriveUsedBytes 0 -FindingsFile $cacheFile
    $planSig1 = @($scan1.Plan | ForEach-Object { "$($_.Path)|$($_.Action)|$($_.Source)" } | Sort-Object) -join ';'
    Assert-Test -Name 'Cold run writes findings file' -Condition (Test-Path -LiteralPath $cacheFile)
    Assert-Test -Name 'Cold run samples everything (Cached=0)' -Condition ($scan1.Cached -eq 0)

    # Warm run: unchanged files reuse decisions; plan identical.
    $scan2 = Invoke-CompressionScan -RootPath $scratch -DriveUsedBytes 0 -FindingsFile $cacheFile
    $planSig2 = @($scan2.Plan | ForEach-Object { "$($_.Path)|$($_.Action)|$($_.Source)" } | Sort-Object) -join ';'
    Assert-Test -Name 'Warm run reuses all file decisions (Cached=3)' -Condition ($scan2.Cached -eq 3)
    Assert-Test -Name 'Warm run plan identical to cold run (parity)' -Condition ($planSig1 -eq $planSig2)
    Assert-Test -Name 'Findings file excluded from its own scan (Scanned stable)' -Condition ($scan2.Scanned -eq $scan1.Scanned)

    # Touch one file (size changes): only it is re-sampled.
    [IO.File]::AppendAllText((Join-Path $scratch 'notes.txt'), ' appended tail')
    $scan3 = Invoke-CompressionScan -RootPath $scratch -DriveUsedBytes 0 -FindingsFile $cacheFile
    Assert-Test -Name 'Changed file re-sampled, others reused (Cached=2)' -Condition ($scan3.Cached -eq 2)

    # Settings change invalidates the whole cache (fingerprint).
    $savedRatio = $MaxRatio
    $script:MaxRatio = 0.10
    $scan4 = Invoke-CompressionScan -RootPath $scratch -DriveUsedBytes 0 -FindingsFile $cacheFile
    Assert-Test -Name 'Settings change invalidates cache (Cached=0)' -Condition ($scan4.Cached -eq 0)
    $script:MaxRatio = $savedRatio

    # Rebuild a valid cache for this scratch root, then present it under a
    # different root: root mismatch must invalidate.
    $null = Invoke-CompressionScan -RootPath $scratch -DriveUsedBytes 0 -FindingsFile $cacheFile
    $other = Join-Path ([IO.Path]::GetTempPath()) ("comp-cache-other-" + $PID)
    New-Item -ItemType Directory -Path $other -Force | Out-Null
    try {
        [IO.File]::WriteAllText((Join-Path $other 'notes.txt'), $helperText)
        $scan5 = Invoke-CompressionScan -RootPath $other -DriveUsedBytes 0 -FindingsFile $cacheFile
        Assert-Test -Name 'Foreign-root cache file ignored (Cached=0)' -Condition ($scan5.Cached -eq 0)
    } finally {
        if (Test-Path -LiteralPath $other) { Remove-Item -LiteralPath $other -Recurse -Force }
    }

    # Corrupt cache file: scan still works and rewrites a valid file.
    Set-Content -LiteralPath $cacheFile -Value '{not json' -Encoding UTF8
    $scan6 = Invoke-CompressionScan -RootPath $scratch -DriveUsedBytes 0 -FindingsFile $cacheFile
    $rewritten = $false
    try { $null = Get-Content -LiteralPath $cacheFile -Raw -Encoding UTF8 | ConvertFrom-Json; $rewritten = $true } catch { }
    Assert-Test -Name 'Corrupt cache ignored + rewritten valid (Cached=0, plan intact)' -Condition ($scan6.Cached -eq 0 -and $rewritten -and @($scan6.Plan).Count -ge 1)

    # NoResume path: empty FindingsFile means no cache read or write.
    $scan7 = Invoke-CompressionScan -RootPath $scratch -DriveUsedBytes 0 -FindingsFile ''
    Assert-Test -Name 'No findings file = always full scan (Cached=0)' -Condition ($scan7.Cached -eq 0)
} finally {
    if (Test-Path -LiteralPath $scratch) { Remove-Item -LiteralPath $scratch -Recurse -Force }
}
