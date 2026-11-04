#Requires -Version 5.1
<#
.SYNOPSIS
    Restores the Microsoft Edge icon on the Windows taskbar.
.DESCRIPTION
    A taskbar pin is just a .lnk file. Edge sometimes writes it with an
    IconLocation pointing to
      %LOCALAPPDATA%\Microsoft\Edge\User Data\<profile>\Edge Profile.ico
    a file it later deletes: the shell then falls back to the generic blank-file
    icon. Clearing the icon cache does not help, because the pointer itself is
    broken and the cache re-primes the same wrong result.

    What this script does:
      1. locates msedge.exe (registry App Paths, standard install folders);
      2. scans taskbar pins, Start menu and desktop shortcuts;
      3. validates every IconLocation (file exists + sound ICO header);
      4. repairs broken ones to "<msedge.exe>,0" and rebuilds stale targets;
      5. reports Edge app/PWA shortcuts (msedge_proxy.exe) without touching them;
      6. notifies the shell (SHChangeNotify + ie4uinit) so icons refresh;
      7. can register itself as a logon scheduled task.
.PARAMETER Path
    Folders to scan instead of the default scope (used by the tests).
.PARAMETER EdgePath
    Explicit msedge.exe. If invalid the script exits with code 2 (no fallback).
.PARAMETER Check
    Diagnose only, change nothing. Exit code 1 when something needs a repair.
.PARAMETER ClearIconCache
    Delete iconcache*.db/IconCache.db and restart Explorer. Last resort only.
.PARAMETER RestartExplorer
    Restart Explorer after a repair. Usually unnecessary: the shell refresh is
    enough (verified on Windows 11 26H2).
.PARAMETER NoShellRefresh
    Skip the shell notification.
.PARAMETER IncludeSystemShortcuts
    Also scan the all-users Start menu and public desktop (may need admin).
.PARAMETER RegisterStartup
    Register the logon scheduled task "EdgeTaskbarIconFix".
.PARAMETER UnregisterStartup
    Remove that scheduled task.
.PARAMETER Quiet
    No console output; the log file is still written.
.PARAMETER LogDirectory
    Log folder. Default: %LOCALAPPDATA%\EdgeIconFix\logs
.EXAMPLE
    .\Repair-EdgeIcon.ps1 -Check
.EXAMPLE
    .\Repair-EdgeIcon.ps1 -RegisterStartup
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [string[]]$Path,
    [string]$EdgePath,
    [switch]$Check,
    [switch]$ClearIconCache,
    [switch]$RestartExplorer,
    [switch]$NoShellRefresh,
    [switch]$IncludeSystemShortcuts,
    [switch]$RegisterStartup,
    [switch]$UnregisterStartup,
    [switch]$Quiet,
    [string]$LogDirectory = (Join-Path $env:LOCALAPPDATA 'EdgeIconFix\logs')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:TaskName = 'EdgeTaskbarIconFix'
$script:DryRun   = [bool]$Check -or [bool]$WhatIfPreference
$script:LogFile  = $null
$script:Stats    = [pscustomobject]@{ Broken = 0; Fixed = 0; Skipped = 0; Failed = 0 }

function Write-Log {
    param(
        [string]$Message,
        [ValidateSet('INFO', 'OK', 'WARN', 'ERROR', 'DEBUG')][string]$Level = 'INFO'
    )
    $line = '{0} [{1,-5}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message
    if ($script:LogFile) {
        try { Add-Content -LiteralPath $script:LogFile -Value $line -Encoding UTF8 -ErrorAction Stop } catch { }
    }
    if ($Quiet -and $Level -ne 'ERROR') { return }
    if ($Level -eq 'DEBUG') { Write-Verbose $Message; return }
    $color = @{ OK = 'Green'; WARN = 'Yellow'; ERROR = 'Red' }[$Level]
    if ($color) { Write-Host $line -ForegroundColor $color } else { Write-Host $line }
}

function Initialize-Log {
    if (-not (Test-Path -LiteralPath $LogDirectory)) {
        New-Item -ItemType Directory -Path $LogDirectory -Force | Out-Null
    }
    $script:LogFile = Join-Path $LogDirectory ('repair-{0}.log' -f (Get-Date -Format 'yyyy-MM-dd'))
    Get-ChildItem -LiteralPath $LogDirectory -Filter 'repair-*.log' -File -ErrorAction SilentlyContinue |
        Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-30) } |
        Remove-Item -Force -ErrorAction SilentlyContinue
}

function Resolve-EdgeExe {
    param([string]$Override)

    if ($Override) {
        if (Test-Path -LiteralPath $Override -PathType Leaf) {
            $item = Get-Item -LiteralPath $Override
            if ($item.VersionInfo.FileVersion) { return $item }
        }
        return $null
    }

    $candidates = New-Object System.Collections.Generic.List[string]
    $keys = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\msedge.exe',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\App Paths\msedge.exe',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\msedge.exe'
    )
    foreach ($key in $keys) {
        $value = $null
        try { $value = (Get-ItemProperty -LiteralPath $key -ErrorAction Stop).'(default)' } catch { }
        if ($value) { $candidates.Add([Environment]::ExpandEnvironmentVariables($value.Trim().Trim('"'))) }
    }
    foreach ($root in @(${env:ProgramFiles(x86)}, $env:ProgramFiles, $env:LOCALAPPDATA)) {
        if (-not $root) { continue }
        $candidates.Add((Join-Path $root 'Microsoft\Edge\Application\msedge.exe'))
        $candidates.Add((Join-Path $root 'Microsoft\EdgeCore\msedge.exe'))
    }
    foreach ($candidate in ($candidates | Select-Object -Unique)) {
        if (Test-Path -LiteralPath $candidate -PathType Leaf) {
            $item = Get-Item -LiteralPath $candidate
            if ($item.VersionInfo.FileVersion) { return $item }
        }
    }
    return $null
}

function Test-IconLocation {
    param([string]$IconLocation, [string]$FallbackPath)

    if ([string]::IsNullOrWhiteSpace($IconLocation)) { return $null }
    $file = $IconLocation
    $index = 0
    $comma = $file.LastIndexOf(',')
    if ($comma -ge 0 -and [int]::TryParse($file.Substring($comma + 1).Trim(), [ref]$index)) {
        $file = $file.Substring(0, $comma)
    }
    $file = [Environment]::ExpandEnvironmentVariables($file.Trim().Trim('"'))
    if (-not $file) { $file = $FallbackPath }
    if (-not $file) { return 'IconLocation has no file and the shortcut has no target' }
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { return "icon file does not exist: $file" }
    if ([IO.Path]::GetExtension($file) -ne '.ico') { return $null }   # exe/dll icons are trusted

    $bytes = [IO.File]::ReadAllBytes($file)
    if ($bytes.Length -lt 6) { return "icon file is truncated ($($bytes.Length) bytes): $file" }
    if ($bytes[0] -ne 0 -or $bytes[1] -ne 0 -or $bytes[2] -ne 1 -or $bytes[3] -ne 0) {
        return "file is not a valid ICO: $file"
    }
    $images = [int]$bytes[4] -bor ([int]$bytes[5] -shl 8)
    if ($images -le 0 -or $bytes.Length -lt 6 + (16 * $images)) { return "ICO directory is corrupt: $file" }
    return $null
}


function Get-Scope {
    param([switch]$IncludeSystem)

    $quickLaunch = Join-Path $env:APPDATA 'Microsoft\Internet Explorer\Quick Launch\User Pinned'
    $scope = @(
        [pscustomobject]@{ Path = (Join-Path $quickLaunch 'TaskBar');   Pinned = $true  },
        [pscustomobject]@{ Path = (Join-Path $quickLaunch 'StartMenu'); Pinned = $true  },
        [pscustomobject]@{ Path = (Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'); Pinned = $false },
        [pscustomobject]@{ Path = (Join-Path $env:USERPROFILE 'Desktop'); Pinned = $false }
    )
    if ($IncludeSystem) {
        $scope += [pscustomobject]@{ Path = (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs'); Pinned = $false }
        $scope += [pscustomobject]@{ Path = (Join-Path $env:PUBLIC 'Desktop'); Pinned = $false }
    }
    return @($scope | Where-Object { $_.Path -and (Test-Path -LiteralPath $_.Path) })
}

function Repair-Shortcuts {
    param([object[]]$Scope, [System.IO.FileInfo]$Edge)

    $shell = New-Object -ComObject WScript.Shell
    $touchedPinned = $false
    $newIcon = '{0},0' -f $Edge.FullName   # same format Explorer uses: <file>,<index>

    foreach ($folder in $Scope) {
        Write-Log "Scanning: $($folder.Path)"
        $links = Get-ChildItem -LiteralPath $folder.Path -Filter '*.lnk' -File -Force -Recurse -ErrorAction SilentlyContinue
        foreach ($link in $links) {
            $shortcut = $null
            try { $shortcut = $shell.CreateShortcut($link.FullName) }
            catch { Write-Log "unreadable shortcut $($link.Name): $($_.Exception.Message)" 'WARN'; continue }

            $target = $shortcut.TargetPath
            if (-not $target) { continue }

            # Edge apps / PWAs: they need their own icon, never point them at msedge.exe
            if ($target -match '(?i)\\msedge_proxy\.exe$') {
                $problem = Test-IconLocation $shortcut.IconLocation $target
                if ($problem) {
                    $script:Stats.Skipped++
                    Write-Log "app   $($link.Name): missing icon, recreate the shortcut from the app ($problem)" 'WARN'
                }
                continue
            }
            if ($target -notmatch '(?i)\\msedge\.exe$') { continue }

            $targetMissing = -not (Test-Path -LiteralPath $target -PathType Leaf)
            $fallback = if ($targetMissing) { $Edge.FullName } else { $target }
            $problem = Test-IconLocation $shortcut.IconLocation $fallback
            if (-not $targetMissing -and -not $problem) {
                Write-Log "ok    $($link.Name) [$($shortcut.IconLocation)]" 'DEBUG'
                continue
            }

            $script:Stats.Broken++
            $reasons = @()
            if ($targetMissing) { $reasons += "target does not exist: $target" }
            if ($problem) { $reasons += $problem }
            Write-Log "broken $($link.Name) -> $($reasons -join '; ')" 'WARN'

            if ($script:DryRun) { continue }
            try {
                if ($targetMissing) { $shortcut.TargetPath = $Edge.FullName }
                $shortcut.IconLocation = $newIcon
                $shortcut.Save()
                $script:Stats.Fixed++
                if ($folder.Pinned) { $touchedPinned = $true }
                Write-Log "fix   $($link.Name) -> icon = $newIcon" 'OK'
            }
            catch {
                $script:Stats.Failed++
                Write-Log "cannot write $($link.Name): $($_.Exception.Message)" 'ERROR'
            }
            finally {
                [void][Runtime.InteropServices.Marshal]::ReleaseComObject($shortcut)
            }
        }
    }
    return $touchedPinned
}


function Invoke-ShellRefresh {
    if (-not ('Shell32.Api' -as [type])) {
        Add-Type -Namespace Shell32 -Name Api -MemberDefinition @'
[DllImport("shell32.dll", CharSet = CharSet.Auto, SetLastError = true)]
public static extern void SHChangeNotify(int eventId, int flags, System.IntPtr item1, System.IntPtr item2);
'@
    }
    # SHCNE_ASSOCCHANGED = 0x08000000, SHCNF_IDLIST = 0
    [Shell32.Api]::SHChangeNotify(0x08000000, 0, [IntPtr]::Zero, [IntPtr]::Zero)
    $ie4uinit = Join-Path $env:SystemRoot 'System32\ie4uinit.exe'
    if (Test-Path -LiteralPath $ie4uinit) { Start-Process -FilePath $ie4uinit -ArgumentList '-show' -WindowStyle Hidden -ErrorAction SilentlyContinue }
    Write-Log 'Shell notified (SHChangeNotify + ie4uinit -show).' 'OK'
}

function Restart-Explorer {
    Write-Log 'Restarting Explorer...' 'WARN'
    Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 2
    if (-not (Get-Process -Name explorer -ErrorAction SilentlyContinue)) {
        Start-Process -FilePath (Join-Path $env:SystemRoot 'explorer.exe') | Out-Null
    }
    Start-Sleep -Seconds 1
}

function Clear-IconCache {
    $files = @()
    $localDb = Join-Path $env:LOCALAPPDATA 'IconCache.db'
    if (Test-Path -LiteralPath $localDb) { $files += $localDb }
    $explorerDb = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Explorer'
    if (Test-Path -LiteralPath $explorerDb) {
        $files += (Get-ChildItem -LiteralPath $explorerDb -Filter 'iconcache*.db' -File -Force -ErrorAction SilentlyContinue)
    }
    if (-not $files) { Write-Log 'No icon cache database found.' 'INFO'; return }
    if ($script:DryRun) {
        foreach ($file in $files) { Write-Log "would delete: $file" 'INFO' }
        return
    }

    $wasRunning = [bool](Get-Process -Name explorer -ErrorAction SilentlyContinue)
    if ($wasRunning) {
        Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue   # the .db files are locked
        Start-Sleep -Seconds 2
    }
    foreach ($file in $files) {
        try { Remove-Item -LiteralPath $file -Force -ErrorAction Stop; Write-Log "deleted: $file" 'OK' }
        catch { Write-Log "locked, skipped: $file" 'WARN' }
    }
    if ($wasRunning) {
        Start-Process -FilePath (Join-Path $env:SystemRoot 'explorer.exe')
        Start-Sleep -Seconds 2
    }
}

function Register-Startup {
    $powerShellExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    if (-not (Test-Path -LiteralPath $powerShellExe)) { $powerShellExe = 'powershell.exe' }
    $arguments = '-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}" -Quiet' -f $PSCommandPath
    $userName = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name

    $action = New-ScheduledTaskAction -Execute $powerShellExe -Argument $arguments -WorkingDirectory (Split-Path -Parent $PSCommandPath)
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User $userName
    $trigger.Delay = 'PT15S'   # let Explorer finish starting before repairing
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
        -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Minutes 10)
    $principal = New-ScheduledTaskPrincipal -UserId $userName -LogonType Interactive -RunLevel Limited

    Register-ScheduledTask -TaskName $script:TaskName -Action $action -Trigger $trigger -Settings $settings `
        -Principal $principal -Force `
        -Description 'Validates and repairs the Microsoft Edge icon in Windows taskbar shortcuts.' | Out-Null
    Write-Log "Scheduled task '$($script:TaskName)' registered: runs at every logon (+15s) for $userName." 'OK'
}

function Unregister-Startup {
    $task = Get-ScheduledTask -TaskName $script:TaskName -ErrorAction SilentlyContinue
    if (-not $task) { Write-Log "Scheduled task '$($script:TaskName)' not found." 'WARN'; return }
    Unregister-ScheduledTask -TaskName $script:TaskName -Confirm:$false
    Write-Log "Scheduled task '$($script:TaskName)' removed." 'OK'
}

# ------------------------------- entry point -------------------------------

Initialize-Log
Write-Log "=== Repair-EdgeIcon: start (user $env:USERNAME) ==="

if ($RegisterStartup -and $UnregisterStartup) {
    Write-Log 'Use either -RegisterStartup or -UnregisterStartup, not both.' 'ERROR'
    exit 2
}
if ($UnregisterStartup) { Unregister-Startup; exit 0 }
if ($RegisterStartup) {
    try { Register-Startup }
    catch { Write-Log "Task registration failed: $($_.Exception.Message)" 'ERROR'; exit 2 }
    exit 0
}

$edge = Resolve-EdgeExe -Override $EdgePath
if (-not $edge) {
    Write-Log 'msedge.exe not found: Edge is not installed or uses a custom path (use -EdgePath).' 'ERROR'
    exit 2
}
Write-Log "Edge: $($edge.FullName) (version $($edge.VersionInfo.FileVersion))"

if ($script:DryRun) { Write-Log 'Diagnose-only mode: nothing will be modified.' 'WARN' }

$scope = if ($Path) {
    @($Path | Where-Object { Test-Path -LiteralPath $_ } |
        ForEach-Object { [pscustomobject]@{ Path = $_; Pinned = $false } })
}
else { Get-Scope -IncludeSystem:$IncludeSystemShortcuts }

if (@($scope).Count -eq 0) { Write-Log 'Nothing to scan.' 'ERROR'; exit 2 }

$pinnedTouched = Repair-Shortcuts -Scope @($scope) -Edge $edge

Write-Log ('Summary: {0} broken, {1} repaired, {2} app shortcuts skipped, {3} errors.' -f `
        $script:Stats.Broken, $script:Stats.Fixed, $script:Stats.Skipped, $script:Stats.Failed)

if ($script:Stats.Fixed -gt 0 -and -not $script:DryRun) {
    if (-not $NoShellRefresh) { Invoke-ShellRefresh }
    if ($ClearIconCache) { Clear-IconCache }
    elseif ($RestartExplorer) { Restart-Explorer }
    elseif ($pinnedTouched -and -not $NoShellRefresh) {
        Write-Log 'The icon should already be up to date; if the taskbar still shows the old one, run again with -RestartExplorer.' 'INFO'
    }
}

$exitCode = 0
if ($script:Stats.Failed -gt 0) { $exitCode = 1 }
elseif ($script:DryRun -and $script:Stats.Broken -gt 0) { $exitCode = 1 }
Write-Log "=== Repair-EdgeIcon: end (exit $exitCode) ==="
exit $exitCode


