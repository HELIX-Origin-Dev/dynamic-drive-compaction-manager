# ── 6. Opt-in Skip Profiles (ini config) ─────────────────────────────
Write-Host '[6] Opt-in Skip Profiles' -ForegroundColor Yellow

# Entry-scope vars the engine/config expect the entry script to provide.
$Apply = $false
$KeepMinMB = 0.001
$MaxRatio = 0.85
$KeepDirs = @('node_modules')
$Root = 'D:\'
$AlwaysCompressPaths = @('*\node_modules\*')
$AlwaysDecompressPaths = @()
$AlwaysDecompressExt = @('.png', '.jpg', '.zip')

$cfgScratch = Join-Path ([IO.Path]::GetTempPath()) ("comp-profiles-test-" + $PID)
$tree = Join-Path $cfgScratch 'tree'
try {
    New-Item -ItemType Directory -Path (Join-Path $cfgScratch 'config\profiles') -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $tree '.git\objects') -Force | Out-Null
    $helperText = ('hello world this compresses very well. ' * 5000)
    [IO.File]::WriteAllText((Join-Path $tree 'notes.txt'), $helperText)
    [IO.File]::WriteAllText((Join-Path $tree '.git\objects\pack.bin'), $helperText)

    Set-Content -LiteralPath (Join-Path $cfgScratch 'config\profiles\vcs.ini') -Encoding UTF8 -Value @(
        '; test profile',
        '[profile]',
        'name = VCS Test',
        '',
        '[skip]',
        'paths = .git, .svn'
    )
    Set-Content -LiteralPath (Join-Path $cfgScratch 'config\app.ini') -Encoding UTF8 -Value @(
        '[profiles]',
        'enabled = vcs, missing-profile'
    )

    # Config resolves the ini next to $scriptRoot and merges profile skips.
    $scriptRoot = $cfgScratch
    . (Join-Path $repoRoot 'src\Core\config.ps1')
    . (Join-Path $repoRoot 'src\Core\engine.ps1')

    $ini = Read-IniFile -Path (Join-Path $cfgScratch 'config\app.ini')
    Assert-Test -Name 'Ini parser reads sections/keys' -Condition ($ini['profiles']['enabled'] -eq 'vcs, missing-profile')
    Assert-Test -Name 'Enabled profile loaded, missing one warned' -Condition (
        @($script:Profiles.Loaded) -contains 'vcs' -and @($script:ProfileWarnings).Count -eq 1 -and "$($script:ProfileWarnings[0])" -like '*missing-profile*')
    Assert-Test -Name 'Profile skip paths merged into SkipTop (deduped)' -Condition (
        @($SkipTop) -contains '.git' -and @($SkipTop) -contains '.svn' -and @($SkipTop) -contains '$RECYCLE.BIN')

    # Scan integration: .git contents are never traversed or planned.
    $scan = Invoke-CompressionScan -RootPath $tree -DriveUsedBytes 0 -FindingsFile ''
    $inGit = @($scan.Plan | Where-Object { $_.Path -like '*\.git\*' })
    Assert-Test -Name 'Profile-skipped paths absent from plan' -Condition ($inGit.Count -eq 0)
    Assert-Test -Name 'Skipped folder boundary itself absent from plan' -Condition (@($scan.Plan | Where-Object { $_.Path -like '*\.git' }).Count -eq 0)
    Assert-Test -Name 'Non-skipped file still scanned/planned' -Condition (@($scan.Plan | Where-Object { $_.Path -like '*notes.txt' }).Count -ge 1)
    Assert-Test -Name 'Skipped dirs pruned from walk (Scanned counts only notes.txt)' -Condition ($scan.Scanned -eq 1) -Detail "Scanned=$($scan.Scanned)"

    # Tier A shipped fragments (locally observed in org trees).
    $boPaths = (Read-IniFile -Path (Join-Path $repoRoot 'config\profiles\build-output.ini'))['skip']['paths']
    $cachePaths = (Read-IniFile -Path (Join-Path $repoRoot 'config\profiles\caches.ini'))['skip']['paths']
    $nodePaths = (Read-IniFile -Path (Join-Path $repoRoot 'config\profiles\node.ini'))['skip']['paths']
    Assert-Test -Name 'Tier A build-output fragments shipped (_site, dist-electron)' -Condition ($boPaths -like '*_site*' -and $boPaths -like '*dist-electron*')
    Assert-Test -Name 'Tier A caches fragments shipped (_cacache, .npm-cache)' -Condition ($cachePaths -like '*_cacache*' -and $cachePaths -like '**.npm-cache*')
    Assert-Test -Name 'Tier A node fragment shipped (.parcel-cache)' -Condition ($nodePaths -like '**.parcel-cache*')

    # Opt-in means opt-in: no ini / nothing enabled = built-in behavior.
    $empty = Get-ProfileSkipPaths -ConfigPath (Join-Path $cfgScratch 'does-not-exist.ini')
    Assert-Test -Name 'Missing ini loads no profiles (parity default)' -Condition (@($empty.SkipPaths).Count -eq 0 -and @($empty.Warnings).Count -eq 0)
    Set-Content -LiteralPath (Join-Path $cfgScratch 'config\app.ini') -Encoding UTF8 -Value @('[profiles]', 'enabled =')
    $none = Get-ProfileSkipPaths -ConfigPath (Join-Path $cfgScratch 'config\app.ini')
    Assert-Test -Name 'Empty enabled list loads nothing' -Condition (@($none.SkipPaths).Count -eq 0 -and @($none.Loaded).Count -eq 0)

    # Fingerprint reacts to profile skips (cache invalidates when toggled).
    $fpWith = Get-SettingsFingerprint
    $SkipTop = @($SkipTop | Where-Object { $_ -ne '.git' -and $_ -ne '.svn' })
    $fpWithout = Get-SettingsFingerprint
    Assert-Test -Name 'Settings fingerprint changes when skips change' -Condition ($fpWith -ne $fpWithout)

    # Ini-persisted defaults: [settings] applies when CLI params unbound
    # (this suite binds none), bad numbers warn and are ignored.
    Set-Content -LiteralPath (Join-Path $cfgScratch 'defaults.ini') -Encoding UTF8 -Value @(
        '[settings]',
        'keepminmb = 2.5',
        'maxratio = 0.7',
        'keepdirs = node_modules, .gitkeep'
    )
    $ConfigFile = Join-Path $cfgScratch 'defaults.ini'
    . (Join-Path $repoRoot 'src\Core\config.ps1')
    Assert-Test -Name 'Ini defaults seed KeepMinMB/MaxRatio/KeepDirs' -Condition (
        $KeepMinMB -eq 2.5 -and $MaxRatio -eq 0.7 -and @($KeepDirs) -contains '.gitkeep' -and $script:Settings.KeepMinMB -eq 2.5)

    Set-Content -LiteralPath (Join-Path $cfgScratch 'defaults.ini') -Encoding UTF8 -Value @(
        '[settings]',
        'keepminmb = banana'
    )
    $ConfigFile = Join-Path $cfgScratch 'defaults.ini'
    . (Join-Path $repoRoot 'src\Core\config.ps1')
    Assert-Test -Name 'Bad ini number warns and keeps prior value' -Condition (
        $KeepMinMB -eq 2.5 -and @($script:ProfileWarnings | Where-Object { $_ -like '*keepminmb*banana*' }).Count -eq 1)

    # No legacy fallback: a root-level-only ini is NOT read (config\ only).
    $legacyRoot = Join-Path $cfgScratch 'legacy'
    New-Item -ItemType Directory -Path (Join-Path $legacyRoot 'profiles') -Force | Out-Null
    Set-Content -LiteralPath (Join-Path $legacyRoot 'app.ini') -Encoding UTF8 -Value @('[profiles]', 'enabled = vcs')
    Set-Content -LiteralPath (Join-Path $legacyRoot 'profiles\vcs.ini') -Encoding UTF8 -Value @('[skip]', 'paths = .legacy')
    $savedScriptRoot = $scriptRoot
    $scriptRoot = $legacyRoot
    $legacyLoaded = Get-ProfileSkipPaths
    $scriptRoot = $savedScriptRoot
    Assert-Test -Name 'Root-level legacy ini is ignored (config\ only)' -Condition (@($legacyLoaded.SkipPaths).Count -eq 0)
} finally {
    if (Test-Path -LiteralPath $cfgScratch) { Remove-Item -LiteralPath $cfgScratch -Recurse -Force }
}
