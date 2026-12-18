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

# Run the compact plan in an elevated worker process and WAIT for it, so
# the caller (TUI session / CLI scan state) survives: plan goes out via a
# temp JSON file, the worker (app.ps1 -ElevatedWorker) applies it and
# writes a result JSON, and the caller merges that result and continues
# in place. Throws when elevation is cancelled or no result comes back.
function Invoke-ElevatedCompact {
  param(
    [Parameter(Mandatory = $true)][object[]]$Items,
    [Parameter(Mandatory = $true)][string]$EntryScriptPath
  )

  $token = [Guid]::NewGuid().ToString('N')
  $planFile = Join-Path ([IO.Path]::GetTempPath()) "ddcm-elev-plan-$token.json"
  $resultFile = Join-Path ([IO.Path]::GetTempPath()) "ddcm-elev-result-$token.json"
  try {
    $planJson = @($Items | ForEach-Object { @{ Path = [string]$_.Path; Action = [string]$_.Action } }) | ConvertTo-Json -Depth 3
    Set-Content -LiteralPath $planFile -Value $planJson -Encoding UTF8

    $psExe = (Get-Process -Id $PID).Path
    if (-not $psExe) { $psExe = 'powershell.exe' }
    $argList = '-NoProfile -ExecutionPolicy Bypass -File "' + $EntryScriptPath + '" -ElevatedWorker -WorkerPlanFile "' + $planFile + '" -WorkerResultFile "' + $resultFile + '"'
    $proc = Start-Process -FilePath $psExe -ArgumentList $argList -Verb RunAs -Wait -PassThru

    if (-not (Test-Path -LiteralPath $resultFile)) {
      throw "elevated worker produced no result (exit $($proc.ExitCode))"
    }
    $res = Get-Content -LiteralPath $resultFile -Raw -Encoding UTF8 | ConvertFrom-Json
    return [pscustomobject]@{ Applied = [int]$res.Applied; Failed = @($res.Failed) }
  } finally {
    if (Test-Path -LiteralPath $planFile) { Remove-Item -LiteralPath $planFile -Force -ErrorAction SilentlyContinue }
    if (Test-Path -LiteralPath $resultFile) { Remove-Item -LiteralPath $resultFile -Force -ErrorAction SilentlyContinue }
  }
}
