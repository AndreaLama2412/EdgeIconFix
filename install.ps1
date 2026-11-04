#Requires -Version 5.1
<#
.SYNOPSIS
    Registers Repair-EdgeIcon.ps1 at Windows logon.
.DESCRIPTION
    Creates (or updates) the "EdgeTaskbarIconFix" scheduled task:
      - trigger : current user logon, 15 seconds delay
      - command : powershell.exe -NoProfile -WindowStyle Hidden -File Repair-EdgeIcon.ps1 -Quiet
      - rights  : standard user (no administrator needed)
      - window  : none (hidden, no popup at logon)

    At every logon the script validates the Edge shortcuts and repairs only the
    broken ones: when everything is fine it does nothing at all.
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\install.ps1
#>
[CmdletBinding()]
param(
    [switch]$NoVerify
)

$ErrorActionPreference = 'Stop'

$scriptPath = Join-Path $PSScriptRoot 'src\Repair-EdgeIcon.ps1'
if (-not (Test-Path -LiteralPath $scriptPath)) { throw "Main script not found: $scriptPath" }

$powerShellExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'

Write-Host "Registering the scheduled task 'EdgeTaskbarIconFix'..." -ForegroundColor Cyan
& $powerShellExe -NoProfile -ExecutionPolicy Bypass -File $scriptPath -RegisterStartup
if ($LASTEXITCODE -ne 0) { throw ('Registration failed (exit {0}).' -f $LASTEXITCODE) }

if (-not $NoVerify) {
    $task = Get-ScheduledTask -TaskName 'EdgeTaskbarIconFix' -ErrorAction SilentlyContinue
    if (-not $task) { throw 'Scheduled task not found after registration.' }

    Write-Host ''
    Write-Host 'Scheduled task registered:' -ForegroundColor Green
    $task | Select-Object TaskName, State | Format-Table -AutoSize
    Get-ScheduledTaskInfo -TaskName $task.TaskName |
        Select-Object LastRunTime, NextRunTime | Format-Table -AutoSize
}

Write-Host ''
Write-Host 'Installation complete. Logs: %LOCALAPPDATA%\EdgeIconFix\logs' -ForegroundColor Green
Write-Host 'Tip: for an immediate check run' -ForegroundColor DarkGray
Write-Host '  powershell -ExecutionPolicy Bypass -File .\src\Repair-EdgeIcon.ps1' -ForegroundColor DarkGray
