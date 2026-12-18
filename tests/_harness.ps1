<#
    Shared harness for the Dynamic Drive Compaction Manager test suites.
    Dot-sourced by Run-Tests.ps1: Assert-Test counters + project root.
    Suites (*.Tests.ps1) must not redeclare these.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
$passed = 0
$failed = 0
$shellExe = if ($PSVersionTable.PSEdition -eq 'Core') { (Get-Process -Id $PID).Path } else { Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe' }

function Assert-Test {
    param(
        [string]$Name,
        [bool]$Condition,
        [string]$Detail = ''
    )
    if ($Condition) {
        $script:passed++
        Write-Host "  [PASS] $Name" -ForegroundColor Green
    } else {
        $script:failed++
        Write-Host "  [FAIL] $Name" -ForegroundColor Red
        if ($Detail) {
            Write-Host "         $Detail" -ForegroundColor DarkRed
        }
    }
}

# Pre-load frame primitives (pure helpers) for suites that need them.
try { . (Join-Path $repoRoot 'src\UI\frame.ps1') } catch { }
