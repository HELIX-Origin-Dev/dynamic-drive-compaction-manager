<#
.SYNOPSIS
    Modular test runner for Dynamic Drive Compaction Manager (PowerShell 5.1 & 7+).

.DESCRIPTION
    Discovers per-area suites (*.Tests.ps1) next to this script, loads the
    shared harness (_harness.ps1), and runs the selected suites in order.
    Use -Filter for targeted runs (matches suite file names, e.g.
    -Filter Engine).

.PARAMETER Filter
    Only run suites whose file name matches this text (case-insensitive
    substring). Default runs every suite.

.PARAMETER ListSuites
    Print the discovered suite names and exit without running tests.
#>
[CmdletBinding()]
param(
    [string]$Filter = '',
    [switch]$ListSuites
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$testsRoot = $PSScriptRoot
$suites = @(
    Get-ChildItem -LiteralPath $testsRoot -Filter '*.Tests.ps1' -File |
        Sort-Object -Property Name |
        Where-Object { -not $Filter -or $_.Name -like "*$Filter*" }
)

if ($ListSuites) {
    $suites | ForEach-Object { Write-Host $_.Name }
    if ($suites.Count -eq 0) { Write-Host '(no suites match)' }
    exit 0
}

if ($suites.Count -eq 0) {
    Write-Host "No test suites match -Filter '$Filter'." -ForegroundColor Red
    exit 2
}

. (Join-Path $testsRoot '_harness.ps1')

Write-Host ''
Write-Host "Dynamic Drive Compaction Manager Test Suite — PowerShell $($PSVersionTable.PSVersion) ($($PSVersionTable.PSEdition))" -ForegroundColor Cyan
Write-Host ('-' * 74) -ForegroundColor DarkGray

foreach ($suite in $suites) {
    Write-Host "Suite: $($suite.Name)" -ForegroundColor DarkCyan
    . $suite.FullName
}

Write-Host ('-' * 74) -ForegroundColor DarkGray
Write-Host "Passed: $passed | Failed: $failed" -ForegroundColor $(if ($failed -eq 0) { 'Green' } else { 'Red' })
if ($failed -gt 0) {
    exit 1
}
exit 0
