# ── 7. Compact Apply (real FSCTL on isolated temp tree) ──────────────
Write-Host '[7] Compact Apply (FSCTL)' -ForegroundColor Yellow

$Apply = $false
$KeepMinMB = 0.001
$MaxRatio = 0.85
$KeepDirs = @('node_modules')
$Root = 'D:\'
$AlwaysCompressPaths = @('*\node_modules\*')
$AlwaysDecompressPaths = @()
$AlwaysDecompressExt = @('.png', '.jpg', '.zip')
. (Join-Path $repoRoot 'src\Core\engine.ps1')

$scratch = Join-Path ([IO.Path]::GetTempPath()) ("comp-apply-test-" + $PID)
New-Item -ItemType Directory -Path $scratch -Force | Out-Null
# Parent may itself be compressed; new files would inherit the bit.
& compact.exe /U /I $scratch | Out-Null
try {
    $text = ('hello world this compresses very well. ' * 5000)
    $fileA = Join-Path $scratch 'notes.txt'
    $fileB = Join-Path $scratch 'img.png'
    $dirC = Join-Path $scratch 'folderc'
    New-Item -ItemType Directory -Path $dirC -Force | Out-Null
    [IO.File]::WriteAllText($fileA, $text)
    [IO.File]::WriteAllText($fileB, $text)
    & compact.exe /C /I /Q $fileB | Out-Null

    $plan = @(
        [pscustomobject]@{ Path = $fileA; Action = 'compress' },
        [pscustomobject]@{ Path = $fileB; Action = 'decompress' },
        [pscustomobject]@{ Path = $dirC; Action = 'compress' }
    )
    $result = Invoke-CompactPlan -Items $plan
    $bitA = [bool]((Get-Item -LiteralPath $fileA).Attributes -band [IO.FileAttributes]::Compressed)
    $bitB = [bool]((Get-Item -LiteralPath $fileB).Attributes -band [IO.FileAttributes]::Compressed)
    $bitC = [bool]((Get-Item -LiteralPath $dirC).Attributes -band [IO.FileAttributes]::Compressed)
    Assert-Test -Name 'FSCTL compress sets NTFS bit on file' -Condition $bitA
    Assert-Test -Name 'FSCTL decompress clears NTFS bit on file' -Condition (-not $bitB)
    Assert-Test -Name 'FSCTL compress sets NTFS bit on folder' -Condition $bitC
    Assert-Test -Name 'Applied counts only successes, no failures' -Condition ($result.Applied -eq 3 -and @($result.Failed).Count -eq 0)

    # Nonexistent path is reported as failed, not fatal.
    $bad = Invoke-CompactPlan -Items @([pscustomobject]@{ Path = (Join-Path $scratch 'nope.txt'); Action = 'compress' })
    Assert-Test -Name 'Missing path recorded in Failed, Applied=0' -Condition ($bad.Applied -eq 0 -and @($bad.Failed).Count -eq 1)

    # Proper dry run: predicts without mutating (bit stays clear, Applied=0).
    $dryFile = Join-Path $scratch 'dry.txt'
    [IO.File]::WriteAllText($dryFile, $text)
    $dry = Invoke-CompactPlan -Items @(
        [pscustomobject]@{ Path = $dryFile; Action = 'compress' },
        [pscustomobject]@{ Path = (Join-Path $scratch 'ghost.txt'); Action = 'compress' }
    ) -DryRun
    $dryBit = [bool]((Get-Item -LiteralPath $dryFile).Attributes -band [IO.FileAttributes]::Compressed)
    Assert-Test -Name 'Dry run predicts success without mutating' -Condition ($dry.WouldApply -eq 1 -and $dry.Applied -eq 0 -and -not $dryBit -and $dry.DryRun)
    Assert-Test -Name 'Dry run predicts missing-path failure' -Condition (@($dry.Failed).Count -eq 1)
} finally {
    if (Test-Path -LiteralPath $scratch) { Remove-Item -LiteralPath $scratch -Recurse -Force }
}
