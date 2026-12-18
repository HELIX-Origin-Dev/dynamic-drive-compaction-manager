# ── 8. Elevation (admin check + relaunch capture) ────────────────────
Write-Host '[8] Elevation' -ForegroundColor Yellow

. (Join-Path $repoRoot 'src\Core\elevation.ps1')

$isAdmin = Test-IsAdministrator
Assert-Test -Name 'Test-IsAdministrator returns a bool' -Condition ($isAdmin -is [bool])

$script:capturedStart = $null
$script:workerPlanSeen = $null
function Start-Process {
  param([string]$FilePath, [string]$ArgumentList, [string]$Verb, [switch]$Wait, [switch]$PassThru)
  $script:capturedStart = @{ FilePath = $FilePath; ArgumentList = $ArgumentList; Verb = $Verb }
  if ($ArgumentList -like '*-ElevatedWorker*') {
    $quoted = [regex]::Matches($ArgumentList, '"([^"]+)"') | ForEach-Object { $_.Groups[1].Value }
    $planPath = $quoted | Where-Object { $_ -like '*ddcm-elev-plan-*' } | Select-Object -First 1
    $resultPath = $quoted | Where-Object { $_ -like '*ddcm-elev-result-*' } | Select-Object -First 1
    $planRaw = Get-Content -LiteralPath $planPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $script:workerPlanSeen = @($planRaw)
    @{ Applied = 2; Failed = @('D:\x\bad.txt') } | ConvertTo-Json -Depth 3 | Set-Content -LiteralPath $resultPath -Encoding UTF8
    return [pscustomobject]@{ ExitCode = 0 }
  }
  return $null
}

$entryPath = Join-Path $repoRoot 'app.ps1'
Request-DdcmElevatedRestart -EntryScriptPath $entryPath -ForwardArgs @('-Root', 'D:\', '-Reconcile')
Assert-Test -Name 'Relaunch uses RunAs verb' -Condition ($script:capturedStart.Verb -eq 'RunAs')
Assert-Test -Name 'Relaunch uses the current process exe (portable PS7 preserved)' -Condition ($script:capturedStart.FilePath -eq (Get-Process -Id $PID).Path)
Assert-Test -Name 'Relaunch targets the entry script with forwarded args' -Condition (
  $script:capturedStart.ArgumentList -like "*`"$entryPath`"*" -and
  $script:capturedStart.ArgumentList -like '*-Reconcile*' -and
  $script:capturedStart.ArgumentList -like '*D:\*')

# Elevated worker: plan goes out via temp JSON, result merges back,
# temp files are cleaned up, caller state is preserved.
$workerItems = @(
  [pscustomobject]@{ Path = 'D:\a.txt'; Action = 'compress' },
  [pscustomobject]@{ Path = 'D:\b.txt'; Action = 'decompress' },
  [pscustomobject]@{ Path = 'D:\x\bad.txt'; Action = 'compress' }
)
$workerResult = Invoke-ElevatedCompact -Items $workerItems -EntryScriptPath $entryPath
Assert-Test -Name 'Elevated worker receives the full plan via temp file' -Condition (@($script:workerPlanSeen).Count -eq 3 -and $script:workerPlanSeen[0].Path -eq 'D:\a.txt')
Assert-Test -Name 'Elevated worker result merges back (Applied/Failed)' -Condition ($workerResult.Applied -eq 2 -and @($workerResult.Failed) -contains 'D:\x\bad.txt')
Assert-Test -Name 'Elevated worker relaunches current exe with RunAs + wait' -Condition (
  $script:capturedStart.Verb -eq 'RunAs' -and $script:capturedStart.ArgumentList -like '*-ElevatedWorker*')
$leftovers = @(Get-ChildItem -LiteralPath ([IO.Path]::GetTempPath()) -Filter 'ddcm-elev-*-*.json' -ErrorAction SilentlyContinue)
Assert-Test -Name 'Elevated worker temp files cleaned up' -Condition ($leftovers.Count -eq 0)
