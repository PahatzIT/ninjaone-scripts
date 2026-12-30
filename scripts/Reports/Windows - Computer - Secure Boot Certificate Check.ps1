<#
.SYNOPSIS
    Checks if the new Secure Boot certificates from 2023 are installed.

.DESCRIPTION
    The old Microsoft certificates for Secure Boot expire in 2026. The
    script reads the state that Windows reports and changes nothing.
    The output is used by conditions in NinjaOne:
      - "[Alert]":                   the certificates are not up to date.
      - "Secure Boot is disabled!":  Secure Boot is turned off.
    Exit codes: 0 = done, 1 = error.
    The log is written to C:\Windows\Logs\NinjaOne-Scripts.

.NOTES
    Author:     Nico Pahatz (gipahani)
    Version:    26.12.1
    Created:    2026-12-30
    Updated:    2026-12-30
    Company:    PahatzIT e.U.

.CHANGELOG
    2026-12-30 - 26.12.1 - Initial version of the script.

.EXAMPLES
    .\Secure-Boot-Certificate-Check.ps1
    Runs the script.
#>

[CmdletBinding()]
param ()

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$LogFolder = Join-Path $env:SystemRoot 'Logs\NinjaOne-Scripts'
$LogFile = Join-Path $LogFolder 'Secure-Boot-Certificate-Check.log'

function Write-Log {
    param ([string]$Message, [string]$Level = 'Info')

    $Line = "[$Level] $Message"
    # Write-Host keeps log lines out of the return values of functions.
    Write-Host $Line
    Add-Content -Path $LogFile -Value "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $Line" -Encoding UTF8
}

try {
    $Identity = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
    if (-not $Identity.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'The script must run as System or as administrator.' }
    if (-not (Test-Path -Path $LogFolder)) { $null = New-Item -Path $LogFolder -ItemType Directory -Force }

    try { $IsEnabled = Confirm-SecureBootUEFI }
    catch [PlatformNotSupportedException] { Write-Log 'This computer starts without UEFI, Secure Boot is not available.'; exit 0 }
    if (-not $IsEnabled) { Write-Log 'Secure Boot is disabled!' 'Warning'; exit 0 }

    $Servicing = Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\SecureBoot\Servicing' -ErrorAction SilentlyContinue
    $Status = if ($Servicing -and $Servicing.UEFICA2023Status) { "$($Servicing.UEFICA2023Status)" } else { 'not reported' }
    $ErrorCode = if ($Servicing -and $Servicing.UEFICA2023Error) { "0x{0:X8}" -f $Servicing.UEFICA2023Error } else { 'none' }
    $Database = [Text.Encoding]::ASCII.GetString((Get-SecureBootUEFI -Name 'db').Bytes)
    $HasCertificate = $Database -match 'Windows UEFI CA 2023'
    $Details = "Status: $Status, error: $ErrorCode, new certificate in the firmware: $(if ($HasCertificate) { 'yes' } else { 'no' })."

    if ($Status -eq 'Updated' -and $HasCertificate) { Write-Log "The Secure Boot certificates are up to date. $Details" }
    else { Write-Log "The Secure Boot certificates are not up to date. $Details" 'Alert' }
    exit 0
}
catch {
    if (Test-Path -Path $LogFolder) { Write-Log $_.Exception.Message 'Error' } else { Write-Host "[Error] $($_.Exception.Message)" }
    exit 1
}
