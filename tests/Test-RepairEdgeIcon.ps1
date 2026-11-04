#Requires -Version 5.1
<#
.SYNOPSIS
    Dependency-free test suite for src\Repair-EdgeIcon.ps1.
.DESCRIPTION
    Each test builds fake .lnk files in a temporary folder and runs the script
    with -Path <folder>, so the real shortcuts of the machine are never touched.
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\tests\Test-RepairEdgeIcon.ps1
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$script:Tool       = Join-Path (Split-Path -Parent $PSScriptRoot) 'src\Repair-EdgeIcon.ps1'
$script:PowerShell  = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$script:Root       = Join-Path $env:TEMP ('edge-icon-fix-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
$script:LogRoot    = Join-Path $script:Root 'logs'
$script:Passed     = 0
$script:Failed     = 0
$script:LastOutput = ''
$script:Edge       = $null

function Initialize-TestEnvironment {
    New-Item -ItemType Directory -Path $script:LogRoot -Force | Out-Null
    if (-not (Test-Path -LiteralPath $script:Tool)) { throw "Script not found: $($script:Tool)" }

    $roots = @(${env:ProgramFiles(x86)}, $env:ProgramFiles, $env:LOCALAPPDATA) | Where-Object { $_ }
    $script:Edge = $roots |
        ForEach-Object { Join-Path $_ 'Microsoft\Edge\Application\msedge.exe' } |
        Where-Object { Test-Path -LiteralPath $_ } |
        Select-Object -First 1
    if (-not $script:Edge) { throw 'Microsoft Edge is not installed: cannot run the tests.' }
}

function New-TestCase {
    $folder = Join-Path $script:Root ([guid]::NewGuid().ToString('N').Substring(0, 6))
    New-Item -ItemType Directory -Path $folder -Force | Out-Null
    return $folder
}

function New-TestShortcut {
    param(
        [Parameter(Mandatory = $true)][string]$Folder,
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][string]$Target,
        [string]$IconLocation,
        [string]$Arguments = ''
    )
    $wsh = New-Object -ComObject WScript.Shell
    try {
        $path = Join-Path $Folder ($Name + '.lnk')
        $shortcut = $wsh.CreateShortcut($path)
        $shortcut.TargetPath = $Target
        if ($Arguments) { $shortcut.Arguments = $Arguments }
        if ($IconLocation) { $shortcut.IconLocation = $IconLocation }
        $shortcut.Save()
        return $path
    }
    finally { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($wsh) }
}

function Get-TestShortcut {
    param([Parameter(Mandatory = $true)][string]$Path)
    $wsh = New-Object -ComObject WScript.Shell
    try {
        $shortcut = $wsh.CreateShortcut($Path)
        return [pscustomobject]@{
            TargetPath   = $shortcut.TargetPath
            IconLocation = $shortcut.IconLocation
            Arguments    = $shortcut.Arguments
        }
    }
    finally { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($wsh) }
}

function New-ValidIconFile {
    param([Parameter(Mandatory = $true)][string]$Path)
    $icon = [System.Drawing.Icon]::ExtractAssociatedIcon((Join-Path $env:SystemRoot 'system32\shell32.dll'))
    $stream = [IO.File]::Create($Path)
    try { $icon.Save($stream) } finally { $stream.Close() }
    return $Path
}

function New-CorruptIconFile {
    param([Parameter(Mandatory = $true)][string]$Path)
    [IO.File]::WriteAllBytes($Path, [byte[]](0x4E, 0x4F, 0x54, 0x41, 0x4E, 0x49, 0x43, 0x4F, 0x4E))
    return $Path
}

function Invoke-Tool {
    param([string]$Folder, [string[]]$Extra = @(), [string]$EdgePath)
    $cliArgs = @(
        '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass',
        '-File', $script:Tool,
        '-Path', $Folder,
        '-LogDirectory', $script:LogRoot,
        '-EdgePath', ($(if ($EdgePath) { $EdgePath } else { $script:Edge }))
    ) + $Extra
    $output = & $script:PowerShell @cliArgs 2>&1
    $script:LastOutput = ($output | Out-String)
    return $LASTEXITCODE
}

function Assert-Equal {
    param($Expected, $Actual, [string]$Message)
    if ([string]$Expected -ne [string]$Actual) {
        throw ('{0} (expected: "{1}" - got: "{2}")' -f $Message, $Expected, $Actual)
    }
}

function Test-Case {
    param([string]$Name, [scriptblock]$Body)
    Write-Host ('  test: {0} ... ' -f $Name) -NoNewline
    try {
        & $Body
        $script:Passed++
        Write-Host 'OK' -ForegroundColor Green
    }
    catch {
        $script:Failed++
        Write-Host 'FAILED' -ForegroundColor Red
        Write-Host ('        {0}' -f $_.Exception.Message) -ForegroundColor Red
        if ($script:LastOutput) {
            Write-Host '        --- script output ---' -ForegroundColor DarkGray
            Write-Host ($script:LastOutput.TrimEnd()) -ForegroundColor DarkGray
        }
    }
    finally { $script:LastOutput = '' }
}

# ------------------------------- test cases -------------------------------

Initialize-TestEnvironment
$edgeIconLocation = '{0},0' -f $script:Edge

Write-Host ''
Write-Host 'Repair-EdgeIcon - test suite' -ForegroundColor Cyan
Write-Host ('Script : {0}' -f $script:Tool)
Write-Host ('Edge   : {0}' -f $script:Edge)
Write-Host ('Temp   : {0}' -f $script:Root)
Write-Host ''

Test-Case 'missing .ico: the shortcut is repaired' {
    $folder = New-TestCase
    $link = New-TestShortcut -Folder $folder -Name 'Edge broken' -Target $script:Edge `
        -IconLocation (Join-Path $folder 'Edge Profile.ico,0') -Arguments '--profile-directory=Default'

    $code = Invoke-Tool -Folder $folder
    Assert-Equal 0 $code 'exit code'
    Assert-Equal $edgeIconLocation (Get-TestShortcut -Path $link).IconLocation 'IconLocation after repair'
    Assert-Equal '--profile-directory=Default' (Get-TestShortcut -Path $link).Arguments 'arguments preserved'
}

Test-Case 'valid .ico: nothing changes' {
    $folder = New-TestCase
    $ico = New-ValidIconFile -Path (Join-Path $folder 'custom.ico')
    $link = New-TestShortcut -Folder $folder -Name 'Edge ok' -Target $script:Edge -IconLocation ('{0},0' -f $ico)

    $before = (Get-TestShortcut -Path $link).IconLocation
    $code = Invoke-Tool -Folder $folder
    Assert-Equal 0 $code 'exit code'
    Assert-Equal $before (Get-TestShortcut -Path $link).IconLocation 'IconLocation untouched'
}

Test-Case 'corrupt .ico: the shortcut is repaired' {
    $folder = New-TestCase
    $ico = New-CorruptIconFile -Path (Join-Path $folder 'corrupt.ico')
    $link = New-TestShortcut -Folder $folder -Name 'Edge corrupt' -Target $script:Edge -IconLocation ('{0},0' -f $ico)

    $code = Invoke-Tool -Folder $folder
    Assert-Equal 0 $code 'exit code'
    Assert-Equal $edgeIconLocation (Get-TestShortcut -Path $link).IconLocation 'IconLocation after repair'
}

Test-Case 'stale target: target and icon are rebuilt' {
    $folder = New-TestCase
    $ghost = Join-Path $folder 'moved\msedge.exe'
    $link = New-TestShortcut -Folder $folder -Name 'Edge moved' -Target $ghost -IconLocation ('{0},0' -f $ghost)

    $code = Invoke-Tool -Folder $folder
    Assert-Equal 0 $code 'exit code'

    $after = Get-TestShortcut -Path $link
    Assert-Equal $script:Edge $after.TargetPath 'TargetPath rebuilt'
    Assert-Equal $edgeIconLocation $after.IconLocation 'IconLocation rebuilt'
}

Test-Case 'PWA shortcut (msedge_proxy.exe): left untouched' {
    $proxy = Join-Path (Split-Path -Parent $script:Edge) 'msedge_proxy.exe'
    if (-not (Test-Path -LiteralPath $proxy)) { throw 'msedge_proxy.exe not found: test not applicable' }

    $folder = New-TestCase
    $link = New-TestShortcut -Folder $folder -Name 'App' -Target $proxy `
        -IconLocation (Join-Path $folder 'Web Applications\app.ico,0')

    $before = (Get-TestShortcut -Path $link).IconLocation
    $code = Invoke-Tool -Folder $folder
    Assert-Equal 0 $code 'exit code'
    Assert-Equal $before (Get-TestShortcut -Path $link).IconLocation 'IconLocation untouched for apps'
}

Test-Case '-Check reports the problem without touching anything' {
    $folder = New-TestCase
    $link = New-TestShortcut -Folder $folder -Name 'Edge diagnose' -Target $script:Edge `
        -IconLocation (Join-Path $folder 'missing.ico,0')

    $before = (Get-TestShortcut -Path $link).IconLocation
    $code = Invoke-Tool -Folder $folder -Extra @('-Check')
    Assert-Equal 1 $code 'exit code in diagnose mode'
    Assert-Equal $before (Get-TestShortcut -Path $link).IconLocation 'IconLocation untouched by -Check'
}

Test-Case 'Edge not installed: exit code 2' {
    $folder = New-TestCase
    $code = Invoke-Tool -Folder $folder -EdgePath (Join-Path $folder 'absent\msedge.exe')
    Assert-Equal 2 $code 'exit code when Edge does not exist'
}

# ------------------------------- summary -------------------------------

Write-Host ''
if ($script:Failed -eq 0) {
    Write-Host ('All tests passed: {0}/{0}' -f $script:Passed) -ForegroundColor Green
}
else {
    Write-Host ('Failed: {0} - passed: {1}' -f $script:Failed, $script:Passed) -ForegroundColor Red
}

Remove-Item -LiteralPath $script:Root -Recurse -Force -ErrorAction SilentlyContinue

if ($script:Failed -gt 0) { exit 1 }
exit 0

