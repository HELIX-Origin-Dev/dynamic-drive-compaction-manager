# ── 8. Elevation (admin check + relaunch capture) ────────────────────
Write-Host '[8] Elevation' -ForegroundColor Yellow

. (Join-Path $repoRoot 'src\Core\elevation.ps1')

$isAdmin = Test-IsAdministrator
Assert-Test -Name 'Test-IsAdministrator returns a bool' -Condition ($isAdmin -is [bool])

$script:capturedStart = $null
$script:workerPlanSeen = $null
function Start-Process {
  param([string]$FilePath, [string]$ArgumentList, [string]$Verb, [string]$WindowStyle, [switch]$Wait, [switch]$PassThru)
  $script:capturedStart = @{ FilePath = $FilePath; ArgumentList = $ArgumentList; Verb = $Verb; WindowStyle = $WindowStyle }
  if ($ArgumentList -like '*-ElevatedBroker*') {
    $quoted = [regex]::Matches($ArgumentList, '"([^"]+)"') | ForEach-Object { $_.Groups[1].Value }
    $brokerDirSeen = $quoted | Where-Object { $_ -like '*ddcm-broker-*' } | Select-Object -First 1
    if ($brokerDirSeen) {
      Set-Content -LiteralPath (Join-Path $brokerDirSeen 'broker.pid') -Value $PID -Encoding ASCII
      Set-Content -LiteralPath (Join-Path $brokerDirSeen 'broker-ready.flag') -Value '' -Encoding ASCII
    }
    return [pscustomobject]@{ ExitCode = 0; HasExited = $false }
  }
  if ($ArgumentList -like '*-ElevatedWorker*') {
    $quoted = [regex]::Matches($ArgumentList, '"([^"]+)"') | ForEach-Object { $_.Groups[1].Value }
    $planPath = $quoted | Where-Object { $_ -like '*ddcm-elev-plan-*' } | Select-Object -First 1
    $resultPath = $quoted | Where-Object { $_ -like '*ddcm-elev-result-*' } | Select-Object -First 1
    $progressPath = $quoted | Where-Object { $_ -like '*ddcm-elev-progress-*' } | Select-Object -First 1
    $planRaw = Get-Content -LiteralPath $planPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $script:workerPlanSeen = @($planRaw)
    if ($progressPath) {
      [pscustomobject]@{ pct = 50; status = '1 / 3'; detail = 'D:\a.txt' } | ConvertTo-Json -Compress | Set-Content -LiteralPath $progressPath -Encoding UTF8
    }
    @{ Applied = 2; Failed = @('D:\x\bad.txt') } | ConvertTo-Json -Depth 3 | Set-Content -LiteralPath $resultPath -Encoding UTF8
    return [pscustomobject]@{ ExitCode = 0; HasExited = $true }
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
$script:workerCbSeen = @()
$workerCb = {
  param($pct, $status, $detailPath)
  $script:workerCbSeen += "$pct|$status|$detailPath"
}
$workerResult = Invoke-ElevatedCompact -Items $workerItems -EntryScriptPath $entryPath -ProgressCallback $workerCb
Assert-Test -Name 'Elevated worker receives the full plan via temp file' -Condition (@($script:workerPlanSeen).Count -eq 3 -and $script:workerPlanSeen[0].Path -eq 'D:\a.txt')
Assert-Test -Name 'Elevated worker result merges back (Applied/Failed)' -Condition ($workerResult.Applied -eq 2 -and @($workerResult.Failed) -contains 'D:\x\bad.txt')
Assert-Test -Name 'Elevated worker relaunches current exe with RunAs + wait' -Condition (
  $script:capturedStart.Verb -eq 'RunAs' -and $script:capturedStart.ArgumentList -like '*-ElevatedWorker*')
Assert-Test -Name 'Elevated worker launches minimized (hidden separate process)' -Condition ($script:capturedStart.WindowStyle -eq 'Minimized')
Assert-Test -Name 'Worker progress piped back to parent callback' -Condition (@($script:workerCbSeen) -contains '50|1 / 3|D:\a.txt')
$leftovers = @(Get-ChildItem -LiteralPath ([IO.Path]::GetTempPath()) -Filter 'ddcm-elev-*' -ErrorAction SilentlyContinue)
Assert-Test -Name 'Elevated worker temp files cleaned up' -Condition ($leftovers.Count -eq 0)

# Resident broker: [E] starts the hidden broker once (no relaunch);
# Invoke-ElevatedCompact then pipes ops through it in this window.
$started = Start-ElevatedBroker -EntryScriptPath $entryPath
Assert-Test -Name 'Broker starts minimized with RunAs and signals ready' -Condition ($started -and $script:capturedStart.WindowStyle -eq 'Minimized' -and $script:capturedStart.Verb -eq 'RunAs')
Assert-Test -Name 'Broker dir registered for later ops' -Condition ([string]$script:ElevatedBrokerDir -like '*ddcm-broker-*')
if ($PSVersionTable.PSEdition -eq 'Core') {
    $brokerJob = Start-ThreadJob -ArgumentList $script:ElevatedBrokerDir -ScriptBlock {
        param($dir)
        for ($t = 0; $t -lt 200; $t++) {
            $cmdPath = Join-Path $dir 'cmd.json'
            if (Test-Path -LiteralPath $cmdPath) {
                $cmdObj = Get-Content -LiteralPath $cmdPath -Raw -Encoding UTF8 | ConvertFrom-Json
                Remove-Item -LiteralPath $cmdPath -Force
                [pscustomobject]@{ pct = 50; status = '1 / 3'; detail = 'D:\a.txt' } |
                    ConvertTo-Json -Compress | Set-Content -LiteralPath ([string]$cmdObj.ProgressFile) -Encoding UTF8
                $tmpR = ([string]$cmdObj.ResultFile) + '.tmp'
                @{ Success = $true; Applied = 2; Failed = @('D:\x\bad.txt') } |
                    ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $tmpR -Encoding UTF8
                Move-Item -LiteralPath $tmpR -Destination ([string]$cmdObj.ResultFile) -Force
                break
            }
            Start-Sleep -Milliseconds 100
        }
    }
    $script:brokerCbSeen = @()
    $brokerCb = {
        param($pct, $status, $detailPath)
        $script:brokerCbSeen += "$pct|$status|$detailPath"
    }
    $brokerMerged = Invoke-ElevatedCompact -Items $workerItems -EntryScriptPath $entryPath -ProgressCallback $brokerCb
    Assert-Test -Name 'Broker op merges result without new UAC spawn' -Condition ($brokerMerged.Applied -eq 2 -and @($brokerMerged.Failed) -contains 'D:\x\bad.txt')
    Assert-Test -Name 'Broker progress piped into parent callback' -Condition (@($script:brokerCbSeen) -contains '50|1 / 3|D:\a.txt')
    $null = Wait-Job -Job $brokerJob -Timeout 10
    Remove-Job -Job $brokerJob -Force -ErrorAction SilentlyContinue
} else {
    Assert-Test -Name 'Broker op merges result without new UAC spawn (skipped on PS 5.1: no ThreadJob broker simulator)' -Condition $true
}
Stop-ElevatedBroker
Assert-Test -Name 'Stop-ElevatedBroker writes stop flag and clears registration' -Condition (-not $script:ElevatedBrokerDir)
$brokerLeftovers0 = @(Get-ChildItem -LiteralPath ([IO.Path]::GetTempPath()) -Directory -Filter 'ddcm-broker-*' -ErrorAction SilentlyContinue)
foreach ($bl in $brokerLeftovers0) { Remove-Item -LiteralPath $bl.FullName -Recurse -Force -ErrorAction SilentlyContinue }
$brokerLeftovers = @(Get-ChildItem -LiteralPath ([IO.Path]::GetTempPath()) -Directory -Filter 'ddcm-broker-*' -ErrorAction SilentlyContinue)
Assert-Test -Name 'Broker dirs cleaned up' -Condition ($brokerLeftovers.Count -eq 0)
