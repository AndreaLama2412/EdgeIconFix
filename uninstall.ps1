#Requires -Version 5.1
<#
.SYNOPSIS
    Removes the automatic run at Windows logon.
.DESCRIPTION
    Deletes the "EdgeTaskbarIconFix" scheduled task created by install.ps1.
    Shortcuts that were already repaired are left alone (they are correct now).
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\uninstall.ps1
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

$scriptPath = Join-Path $PSScriptRoot 'src\Repair-EdgeIcon.ps1'
if (-not (Test-Path -LiteralPath $scriptPath)) { throw "Main script not found: $scriptPath" }

$powerShellExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'

Write-Host "Removing the scheduled task 'EdgeTaskbarIconFix'..." -ForegroundColor Cyan
& $powerShellExe -NoProfile -ExecutionPolicy Bypass -File $scriptPath -UnregisterStartup

if (Get-ScheduledTask -TaskName 'EdgeTaskbarIconFix' -ErrorAction SilentlyContinue) {
    throw 'Scheduled task still present after removal.'
}

Write-Host ''
Write-Host 'Uninstall complete.' -ForegroundColor Green
