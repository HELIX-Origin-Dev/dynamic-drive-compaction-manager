# config.ps1 — TUI-mutable settings seed + menu model for Drive Compression
# Manager. Dot-sourced by app.ps1 (entry), which sets $scriptRoot
# and defines the CLI parameters ($Apply/$KeepMinMB/$MaxRatio/$KeepDirs/$Root)
# BEFORE dot-sourcing. Mirrors HELIX App Manager's config module role.

$SkipTop = @('$RECYCLE.BIN', 'System Volume Information', 'Recovery')
$CompressedBit = [IO.FileAttributes]::Compressed

# ── Ini + opt-in skip profiles ──────────────────────────────────────────
# app.ini (tool root) enables profiles by name under [profiles];
# each enabled profile is profiles\<name>.ini and may contribute [skip]
# paths (folder-name fragments excluded from traversal, same matching as
# $SkipTop). No ini / nothing enabled = built-in behavior only (parity).
function Read-IniFile {
  param([string]$Path)
  $data = @{}
  $section = ''
  foreach ($rawLine in (Get-Content -LiteralPath $Path -Encoding UTF8)) {
    $line = $rawLine.Trim()
    if (-not $line -or $line.StartsWith(';') -or $line.StartsWith('#')) { continue }
    if ($line.StartsWith('[') -and $line.EndsWith(']')) {
      $section = $line.Substring(1, $line.Length - 2).Trim().ToLowerInvariant()
      if (-not $data.ContainsKey($section)) { $data[$section] = @{} }
      continue
    }
    $eq = $line.IndexOf('=')
    if ($eq -lt 1) { continue }
    $key = $line.Substring(0, $eq).Trim().ToLowerInvariant()
    $value = $line.Substring($eq + 1).Trim()
    if (-not $data.ContainsKey($section)) { $data[$section] = @{} }
    if ($data[$section].ContainsKey($key)) { $data[$section][$key] = $data[$section][$key] + ',' + $value }
    else { $data[$section][$key] = $value }
  }
  return $data
}

function Split-IniList {
  param([string]$Value = '')
  return @($Value -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
}

function Resolve-ConfigIniPath {
  try { return (Join-Path $scriptRoot 'config\app.ini') }
  catch { return (Join-Path ([IO.Path]::GetTempPath()) 'helix-drive-compression-logs\app.ini') }
}

function Get-ProfileSkipPaths {
  param([string]$ConfigPath = '')
  $result = [pscustomobject]@{ SkipPaths = @(); Loaded = @(); Warnings = @() }
  if (-not $ConfigPath) { $ConfigPath = Resolve-ConfigIniPath }
  if (-not (Test-Path -LiteralPath $ConfigPath)) { return $result }
  try { $ini = Read-IniFile -Path $ConfigPath } catch { return $result }
  if (-not $ini.ContainsKey('profiles')) { return $result }
  $enabled = @()
  if ($ini['profiles'].ContainsKey('enabled')) { $enabled = @(Split-IniList $ini['profiles']['enabled']) }
  if ($enabled.Count -eq 0) { return $result }
  $profilesDir = Join-Path (Split-Path -Parent $ConfigPath) 'profiles'
  $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
  $skips = New-Object 'System.Collections.Generic.List[string]'
  $loaded = New-Object 'System.Collections.Generic.List[string]'
  $warnings = New-Object 'System.Collections.Generic.List[string]'
  foreach ($name in $enabled) {
    $profilePath = Join-Path $profilesDir ($name.ToLowerInvariant() + '.ini')
    if (-not (Test-Path -LiteralPath $profilePath)) {
      $warnings.Add("profile '$name' enabled in app.ini but not found: $profilePath")
      continue
    }
    try {
      $profile = Read-IniFile -Path $profilePath
      $loaded.Add($name)
      if ($profile.ContainsKey('skip') -and $profile['skip'].ContainsKey('paths')) {
        foreach ($frag in @(Split-IniList $profile['skip']['paths'])) {
          if ($seen.Add($frag)) { $skips.Add($frag) }
        }
      }
    } catch {
      $warnings.Add("profile '$name' could not be loaded: $profilePath")
    }
  }
  $result.SkipPaths = $skips.ToArray()
  $result.Loaded = $loaded.ToArray()
  $result.Warnings = $warnings.ToArray()
  return $result
}

if (-not (Get-Variable -Name ConfigFile -Scope Script -ErrorAction SilentlyContinue)) { $script:ConfigFile = '' }
$script:Profiles = Get-ProfileSkipPaths -ConfigPath $ConfigFile
$script:ProfileWarnings = @($script:Profiles.Warnings)
if (@($script:Profiles.SkipPaths).Count -gt 0) {
  $merged = New-Object 'System.Collections.Generic.List[string]'
  $seenSkip = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
  foreach ($frag in (@($SkipTop) + @($script:Profiles.SkipPaths))) {
    if ($seenSkip.Add([string]$frag)) { $merged.Add([string]$frag) }
  }
  $SkipTop = $merged.ToArray()
}

# Ini-persisted defaults: [settings] in app.ini seeds
# KeepMinMB/MaxRatio/KeepDirs when the matching CLI param was NOT bound
# (explicit CLI > ini > entry defaults). Bad values warn and are ignored.
$script:ConfigWarnings = @()
try {
  $iniPathForDefaults = if ($ConfigFile) { $ConfigFile } else { Resolve-ConfigIniPath }
  if ($iniPathForDefaults -and (Test-Path -LiteralPath $iniPathForDefaults)) {
    $iniForDefaults = Read-IniFile -Path $iniPathForDefaults
    if ($iniForDefaults.ContainsKey('settings')) {
      if (-not (Get-Variable -Name BoundKeepMinMB -Scope Script -ErrorAction SilentlyContinue)) { $script:BoundKeepMinMB = $false }
      if (-not (Get-Variable -Name BoundMaxRatio -Scope Script -ErrorAction SilentlyContinue)) { $script:BoundMaxRatio = $false }
      if (-not (Get-Variable -Name BoundKeepDirs -Scope Script -ErrorAction SilentlyContinue)) { $script:BoundKeepDirs = $false }
      $settingsIni = $iniForDefaults['settings']
      if ($settingsIni.ContainsKey('keepminmb') -and -not $BoundKeepMinMB) {
        $parsedNum = 0.0
        if ([double]::TryParse($settingsIni['keepminmb'], [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$parsedNum)) { $KeepMinMB = $parsedNum }
        else { $script:ConfigWarnings += @("app.ini [settings] keepminmb '$($settingsIni['keepminmb'])' is not a number - ignored") }
      }
      if ($settingsIni.ContainsKey('maxratio') -and -not $BoundMaxRatio) {
        $parsedNum = 0.0
        if ([double]::TryParse($settingsIni['maxratio'], [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$parsedNum)) { $MaxRatio = $parsedNum }
        else { $script:ConfigWarnings += @("app.ini [settings] maxratio '$($settingsIni['maxratio'])' is not a number - ignored") }
      }
      if ($settingsIni.ContainsKey('keepdirs') -and -not $BoundKeepDirs) {
        $keepDirsIni = @(Split-IniList $settingsIni['keepdirs'])
        if ($keepDirsIni.Count -gt 0) { $KeepDirs = $keepDirsIni }
      }
    }
  }
} catch { }
$script:ProfileWarnings = @($script:ProfileWarnings) + @($script:ConfigWarnings)

# TUI-mutable settings (CLI params seed these).
$seedMode = 'DRY RUN'
try { if ($Reconcile) { $seedMode = 'RECONCILE' } } catch { }
$script:Settings = @{
  Mode       = $seedMode
  KeepMinMB  = $KeepMinMB
  MaxRatio   = $MaxRatio
  KeepDirs   = $KeepDirs
}
$script:Root = $Root
$script:RunStartedAt = Get-Date
$script:IsAdmin = $false
try { $script:IsAdmin = Test-IsAdministrator } catch { }

# Findings-cache defaults (entry params win when present).
if (-not (Get-Variable -Name NoResume -Scope Script -ErrorAction SilentlyContinue)) { $script:NoResume = $false }
if (-not (Get-Variable -Name FindingsFile -Scope Script -ErrorAction SilentlyContinue)) { $script:FindingsFile = '' }
try { $script:FindingsDir = Join-Path $scriptRoot 'logs' }
catch { $script:FindingsDir = Join-Path ([IO.Path]::GetTempPath()) 'helix-drive-compression-logs' }

# TUI menu model: at the Dashboard the left pane shows this main menu.
# Entering a section replaces the left pane with that section's list/context
# (back on Esc); scan/apply progress renders in DETAILS & STATUS and the
# CONSOLE pane shows the latest output tail.
$script:TuiSection = 'Dashboard'
$script:TuiMenu = @(
  @{ Key = '1'; Title = 'Scan & Reconcile a Drive'; Section = 'Scan & Reconcile'; Desc = 'Measure benefit per file, then compress/decompress mismatches (mode-gated)' },
  @{ Key = '2'; Title = 'Drive Status';       Section = 'Drive Status'; Desc = 'List drives with used/free space' },
  @{ Key = '3'; Title = 'Settings';           Section = 'Settings';    Desc = 'Mode (DRY RUN/RECONCILE), size floor, scan ratio threshold' }
)
