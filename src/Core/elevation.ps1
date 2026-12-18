# elevation.ps1 — privilege detection + self-elevation relaunch.
# Adopted from the trio Elevation modules (mklink/CFA/Utility pattern):
# reconcile touches protected locations (Windows, Program Files, other
# profiles) that require elevation, so the tool can relaunch itself
# elevated on request. Dot-sourced by app.ps1 BEFORE config.ps1.

function Test-IsAdministrator {
  try {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
  } catch {
    return $false
  }
}

function Request-DdcmElevatedRestart {
  param(
    [Parameter(Mandatory = $true)][string]$EntryScriptPath,
    [string[]]$ForwardArgs = @()
  )

  # Relaunch with the exact exe hosting this process (portable PS7
  # override from powershell.ini is preserved across the elevation).
  $psExe = (Get-Process -Id $PID).Path
  if (-not $psExe) { $psExe = 'powershell.exe' }

  $argList = New-Object System.Collections.Generic.List[string]
  $argList.Add('-NoProfile')
  $argList.Add('-ExecutionPolicy')
  $argList.Add('Bypass')
  $argList.Add('-File')
  $argList.Add("`"$EntryScriptPath`"")
  foreach ($a in $ForwardArgs) {
    $argList.Add($a)
  }

  Start-Process -FilePath $psExe -ArgumentList ($argList -join ' ') -Verb RunAs
}


# Start the resident hidden elevated broker (separate minimized process
# that hides its own console and stays alive for later ops). One UAC
# consent here; Invoke-ElevatedCompact then pipes every later apply
# through the broker instead of spawning (and re-prompting) per op.
# Returns $true when the broker signals ready within ~60s.
function Start-ElevatedBroker {
  param(
    [Parameter(Mandatory = $true)][string]$EntryScriptPath
  )

  $brokerDir = Join-Path ([IO.Path]::GetTempPath()) ("ddcm-broker-" + [Guid]::NewGuid().ToString('N'))
  $null = New-Item -ItemType Directory -Path $brokerDir -Force
  $psExe = (Get-Process -Id $PID).Path
  if (-not $psExe) { $psExe = 'powershell.exe' }
  $argList = '-NoProfile -ExecutionPolicy Bypass -File "' + $EntryScriptPath + '" -ElevatedBroker -BrokerDir "' + $brokerDir + '"'
  try {
    $proc = Start-Process -FilePath $psExe -ArgumentList $argList -Verb RunAs -WindowStyle Minimized -PassThru
  } catch {
    Remove-Item -LiteralPath $brokerDir -Recurse -Force -ErrorAction SilentlyContinue
    throw
  }
  $readyFile = Join-Path $brokerDir 'broker-ready.flag'
  for ($try = 0; $try -lt 240; $try++) {
    if (Test-Path -LiteralPath $readyFile) {
      $script:ElevatedBrokerDir = $brokerDir
      return $true
    }
    if ($proc.HasExited) { break }
    Start-Sleep -Milliseconds 250
    $proc.Refresh()
  }
  try { Set-Content -LiteralPath (Join-Path $brokerDir 'broker-stop.flag') -Value '' } catch { }
  Remove-Item -LiteralPath $brokerDir -Recurse -Force -ErrorAction SilentlyContinue
  return $false
}

# Ask the broker to exit (it checks between ops) and forget it locally.
function Stop-ElevatedBroker {
  $brokerDir = $null
  try { $brokerDir = [string]$script:ElevatedBrokerDir } catch { }
  if (-not $brokerDir) { return }
  try { Set-Content -LiteralPath (Join-Path $brokerDir 'broker-stop.flag') -Value '' } catch { }
  try { $script:ElevatedBrokerDir = $null } catch { }
}

# Run the compact plan in an elevated worker process and WAIT for it, so
# the caller (TUI session / CLI scan state) survives: plan goes out via a
# temp JSON file, the worker (app.ps1 -ElevatedWorker) applies it and
# writes a result JSON, and the caller merges that result and continues
# in place. Throws when elevation is cancelled or no result comes back.
# An elevated process always gets its OWN console window under UAC (it
# cannot share the parent's), so the worker launches minimized and
# streams progress lines to a temp JSONL file; the parent polls that
# file and forwards progress to its ProgressCallback, so the ACTIVE
# window tells the story while the worker window stays out of the way.
function Invoke-ElevatedCompact {
  param(
    [Parameter(Mandatory = $true)][object[]]$Items,
    [Parameter(Mandatory = $true)][string]$EntryScriptPath,
    [scriptblock]$ProgressCallback
  )

  $token = [Guid]::NewGuid().ToString('N')
  $planFile = Join-Path ([IO.Path]::GetTempPath()) "ddcm-elev-plan-$token.json"
  $resultFile = Join-Path ([IO.Path]::GetTempPath()) "ddcm-elev-result-$token.json"
  $progressFile = Join-Path ([IO.Path]::GetTempPath()) "ddcm-elev-progress-$token.jsonl"

  # Broker path: a resident hidden broker (started by [E]) is alive —
  # hand the plan over via its command file and pipe progress/results
  # back here. No second UAC prompt, no new visible window.
  $brokerDir = $null
  try { $brokerDir = [string]$script:ElevatedBrokerDir } catch { }
  if ($brokerDir -and (Test-Path -LiteralPath (Join-Path $brokerDir 'broker-ready.flag'))) {
    $brokerAlive = $true
    $pidFile = Join-Path $brokerDir 'broker.pid'
    if (Test-Path -LiteralPath $pidFile) {
      $brokerPid = 0
      try { $brokerPid = [int](Get-Content -LiteralPath $pidFile -Raw) } catch { }
      if ($brokerPid -gt 0 -and -not (Get-Process -Id $brokerPid -ErrorAction SilentlyContinue)) { $brokerAlive = $false }
    }
    if ($brokerAlive) {
      $brokerRan = $false
      try {
        $bPlanFile = Join-Path $brokerDir "plan-$token.json"
        $bResultFile = Join-Path $brokerDir "result-$token.json"
        $bProgressFile = Join-Path $brokerDir "progress-$token.jsonl"
        $bPlanJson = @($Items | ForEach-Object { @{ Path = [string]$_.Path; Action = [string]$_.Action } }) | ConvertTo-Json -Depth 3
        Set-Content -LiteralPath $bPlanFile -Value $bPlanJson -Encoding UTF8
        $cmdTmp = Join-Path $brokerDir "cmd-$token.tmp"
        [pscustomobject]@{ PlanFile = $bPlanFile; ResultFile = $bResultFile; ProgressFile = $bProgressFile } |
          ConvertTo-Json -Depth 3 | Set-Content -LiteralPath $cmdTmp -Encoding UTF8
        Move-Item -LiteralPath $cmdTmp -Destination (Join-Path $brokerDir 'cmd.json') -Force
        $brokerRan = $true
        $seenLines = 0
        $drainBrokerProgress = {
          if ($ProgressCallback -and (Test-Path -LiteralPath $bProgressFile)) {
            $lines = @(Get-Content -LiteralPath $bProgressFile -ErrorAction SilentlyContinue)
            for ($li = $seenLines; $li -lt $lines.Count; $li++) {
              try {
                $o = $lines[$li] | ConvertFrom-Json
                $null = & $ProgressCallback ([int]$o.pct) ([string]$o.status) ([string]$o.detail)
              } catch { }
            }
            $seenLines = $lines.Count
          }
        }
        while (-not (Test-Path -LiteralPath $bResultFile)) {
          & $drainBrokerProgress
          $brokerPidNow = 0
          try { $brokerPidNow = [int](Get-Content -LiteralPath $pidFile -Raw) } catch { }
          if ($brokerPidNow -gt 0 -and -not (Get-Process -Id $brokerPidNow -ErrorAction SilentlyContinue)) {
            throw 'elevated broker exited before completing the operation'
          }
          Start-Sleep -Milliseconds 250
        }
        & $drainBrokerProgress
        $bRes = Get-Content -LiteralPath $bResultFile -Raw -Encoding UTF8 | ConvertFrom-Json
        if (-not [bool]$bRes.Success) { throw [string]$bRes.Error }
        return [pscustomobject]@{ Applied = [int]$bRes.Applied; Failed = @($bRes.Failed) }
      } catch {
        if ($brokerRan -and (Test-Path -LiteralPath (Join-Path $brokerDir 'cmd.json') -ErrorAction SilentlyContinue) -eq $false) { throw }
        if ($brokerRan) { throw }
        # broker unavailable before taking the op: fall through to one-shot worker
      }
    }
  }

  try {
    $planJson = @($Items | ForEach-Object { @{ Path = [string]$_.Path; Action = [string]$_.Action } }) | ConvertTo-Json -Depth 3
    Set-Content -LiteralPath $planFile -Value $planJson -Encoding UTF8

    $psExe = (Get-Process -Id $PID).Path
    if (-not $psExe) { $psExe = 'powershell.exe' }
    $argList = '-NoProfile -ExecutionPolicy Bypass -File "' + $EntryScriptPath + '" -ElevatedWorker -WorkerPlanFile "' + $planFile + '" -WorkerResultFile "' + $resultFile + '" -WorkerProgressFile "' + $progressFile + '"'
    $proc = Start-Process -FilePath $psExe -ArgumentList $argList -Verb RunAs -WindowStyle Minimized -PassThru

    # Poll worker progress into the caller's callback until it exits.
    $seenLines = 0
    $drainProgress = {
      if ($ProgressCallback -and (Test-Path -LiteralPath $progressFile)) {
        $lines = @(Get-Content -LiteralPath $progressFile -ErrorAction SilentlyContinue)
        for ($li = $seenLines; $li -lt $lines.Count; $li++) {
          try {
            $o = $lines[$li] | ConvertFrom-Json
            $null = & $ProgressCallback ([int]$o.pct) ([string]$o.status) ([string]$o.detail)
          } catch { }
        }
        $seenLines = $lines.Count
      }
    }
    while (-not $proc.HasExited) {
      & $drainProgress
      Start-Sleep -Milliseconds 250
      $proc.Refresh()
    }
    & $drainProgress

    if (-not (Test-Path -LiteralPath $resultFile)) {
      throw "elevated worker produced no result (exit $($proc.ExitCode))"
    }
    $res = Get-Content -LiteralPath $resultFile -Raw -Encoding UTF8 | ConvertFrom-Json
    return [pscustomobject]@{ Applied = [int]$res.Applied; Failed = @($res.Failed) }
  } finally {
    if (Test-Path -LiteralPath $planFile) { Remove-Item -LiteralPath $planFile -Force -ErrorAction SilentlyContinue }
    if (Test-Path -LiteralPath $resultFile) { Remove-Item -LiteralPath $resultFile -Force -ErrorAction SilentlyContinue }
    if (Test-Path -LiteralPath $progressFile) { Remove-Item -LiteralPath $progressFile -Force -ErrorAction SilentlyContinue }
  }
}
