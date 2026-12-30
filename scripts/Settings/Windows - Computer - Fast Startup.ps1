<#
.SYNOPSIS
    Enables or disables Fast Startup.

.DESCRIPTION
    Sets the Windows option "Turn on fast startup" for the computer.
    Only Fast Startup is changed, hibernation itself is not touched.
    The setting applies from the next shutdown. A restart is not needed.

    Exit codes: 0 = Fast Startup is set as selected, 1 = error.
    The log is written to C:\Windows\Logs\NinjaOne-Scripts.

.PARAMETER FastStartup
    Enable or Disable.

.NOTES
    Author:     Nico Pahatz (gipahani)
    Version:    26.12.1
    Created:    2026-12-30
    Updated:    2026-12-30
    Company:    PahatzIT e.U.

.CHANGELOG
    2026-12-30 - 26.12.1 - Initial version of the script.

.EXAMPLES
    .\Set-FastStartup.ps1 -FastStartup "Disable"
    Disables Fast Startup.
#>

[CmdletBinding()]
param (
    [string]$FastStartup = $env:fastStartup
)

$ErrorActionPreference = 'Stop'

$PowerKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power'
$HibernateKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\Power'
$PolicyKey = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'
$LogFolder = Join-Path $env:SystemRoot 'Logs\NinjaOne-Scripts'
$LogFile = Join-Path $LogFolder 'Fast-Startup.log'

function Write-Log {
    param ([string]$Message, [string]$Level = 'Info')

    $Line = "[$Level] $Message"
    Write-Output $Line
    Add-Content -Path $LogFile -Value "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $Line" -Encoding UTF8
}

function Get-RegistryNumber {
    # Returns the value, or nothing if it does not exist.
    param ([string]$Key, [string]$Name)

    $Item = Get-ItemProperty -Path $Key -Name $Name -ErrorAction SilentlyContinue
    if ($null -ne $Item) { return $Item.$Name }
}

try {
    if (-not (Test-Path -Path $LogFolder)) { $null = New-Item -Path $LogFolder -ItemType Directory -Force }

    $FastStartup = "$FastStartup".Trim()
    if ($FastStartup -notin 'Enable', 'Disable') { throw "Fast Startup: '$FastStartup' is not valid. Use Enable or Disable. Nothing was changed." }
    $Target = if ($FastStartup -eq 'Enable') { 1 } else { 0 }

    $Current = Get-RegistryNumber -Key $PowerKey -Name 'HiberbootEnabled'
    if ($Current -eq $Target) { Write-Log "Fast Startup is already set to $FastStartup." }
    else {
        if (-not (Test-Path -Path $PowerKey)) { $null = New-Item -Path $PowerKey -Force }
        $null = New-ItemProperty -Path $PowerKey -Name 'HiberbootEnabled' -Value $Target -PropertyType DWord -Force
        if ((Get-RegistryNumber -Key $PowerKey -Name 'HiberbootEnabled') -ne $Target) { throw 'The value could not be saved.' }
        $OldText = if ($null -eq $Current) { 'not set' } else { $Current }
        Write-Log "Fast Startup: $FastStartup (HiberbootEnabled: $OldText -> $Target)." 'Set'
    }

    # Things that would override the setting.
    if ($Target -eq 0 -and (Get-RegistryNumber -Key $PolicyKey -Name 'HiberbootEnabled') -eq 1) {
        throw 'The policy "Require use of fast startup" is active and keeps Fast Startup on. Remove this policy.'
    }
    if ($Target -eq 1) {
        $Hibernate = Get-RegistryNumber -Key $HibernateKey -Name 'HibernateEnabled'
        if ($null -eq $Hibernate) { $Hibernate = Get-RegistryNumber -Key $HibernateKey -Name 'HibernateEnabledDefault' }
        if ($Hibernate -eq 0) { throw 'Hibernation is turned off. Fast Startup does not work without it. Turn it on with: powercfg /hibernate on' }
    }
    exit 0
}
catch {
    if (Test-Path -Path $LogFolder) { Write-Log $_.Exception.Message 'Error' } else { Write-Output "[Error] $($_.Exception.Message)" }
    exit 1
}
