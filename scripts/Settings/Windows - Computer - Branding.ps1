<#
.SYNOPSIS
    Sets the support information of the computer in the Windows settings.

.DESCRIPTION
    Sets phone number, hours and website of the support. Windows shows
    them in Settings under System - About in the section "Support".
    Manufacturer and model of the computer are never changed.

    How the fields work:
      - Empty field:       the entry is not touched.
      - "Not Configured":  the entry is removed.
      - Any other text:    the entry is set to this text.
      - Characters that NinjaOne does not allow in text fields can be
        written as {amp} {pipe} {semicolon} {dollar} {lt} {gt} {excl}.

    All input is checked first. If one entry is invalid, nothing is
    changed. The old values are written to the log.

    Exit codes: 0 = done, 1 = error.
    The log is written to C:\Windows\Logs\NinjaOne-Scripts.

.PARAMETER SupportPhone
    Phone number of the support.

.PARAMETER SupportHours
    Hours in which the support is available.

.PARAMETER SupportUrl
    Address of the support page. It must start with https:// or http://.

.NOTES
    Author:     Nico Pahatz (gipahani)
    Version:    26.12.2
    Created:    2026-12-30
    Updated:    2026-12-30
    Company:    PahatzIT e.U.

.CHANGELOG
    2026-12-30 - 26.12.2 - Removed the fields Manufacturer and Model.
    2026-12-30 - 26.12.1 - Initial version of the script.

.EXAMPLES
    .\Set-ComputerBranding.ps1 -SupportHours "Mo-Fr 08:00-17:00" -SupportPhone "Not Configured"
    Sets the support hours and removes the support phone number.
#>

[CmdletBinding()]
param (
    [string]$SupportPhone,
    [string]$SupportHours,
    [string]$SupportUrl
)

$ErrorActionPreference = 'Stop'

$BrandingKey = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\OEMInformation'
$LogFolder = Join-Path $env:SystemRoot 'Logs\NinjaOne-Scripts'
$LogFile = Join-Path $LogFolder 'Computer-Branding.log'
$Fields = 'SupportPhone', 'SupportHours', 'SupportUrl'
$Tokens = @{ '{amp}' = '&'; '{pipe}' = '|'; '{semicolon}' = ';'; '{dollar}' = '$'; '{lt}' = '<'; '{gt}' = '>'; '{excl}' = '!' }

function Write-Log {
    param ([string]$Message, [string]$Level = 'Info')

    $Line = "[$Level] $Message"
    Write-Output $Line
    Add-Content -Path $LogFile -Value "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $Line" -Encoding UTF8
}

function Get-FieldValue {
    # NinjaOne passes script variables as environment variables.
    param ([string]$Name, [hashtable]$BoundParameters)

    $Value = if ($BoundParameters.ContainsKey($Name)) { "$($BoundParameters[$Name])" } else { "$([Environment]::GetEnvironmentVariable($Name))" }
    foreach ($Token in $Tokens.Keys) { $Value = $Value.Replace($Token, $Tokens[$Token]) }
    return $Value.Trim()
}

function Get-BrandingValue {
    # Returns the current text, or nothing if the entry does not exist.
    param ([string]$Name)

    $Item = Get-ItemProperty -Path $BrandingKey -Name $Name -ErrorAction SilentlyContinue
    if ($null -ne $Item) { return "$($Item.$Name)" }
}

try {
    if (-not (Test-Path -Path $LogFolder)) { $null = New-Item -Path $LogFolder -ItemType Directory -Force }

    # Read and check the input
    $Selected = [ordered]@{}
    foreach ($Field in $Fields) {
        $Value = Get-FieldValue -Name $Field -BoundParameters $PSBoundParameters
        if ($Value) { $Selected[$Field] = $Value }
    }
    if ($Selected.Count -eq 0) { throw 'No field is filled in. Nothing was changed.' }
    $Url = $Selected['SupportUrl']
    if ($Url -and $Url -ne 'Not Configured' -and $Url -notmatch '^https?://[^\s/]+\.[^\s/]+(/\S*)?$') {
        throw "SupportUrl: '$Url' is not valid. Use an address like https://www.example.com. Nothing was changed."
    }

    if (-not (Test-Path -Path $BrandingKey)) { $null = New-Item -Path $BrandingKey -Force }
    $Changed = 0
    foreach ($Field in $Selected.Keys) {
        $Old = Get-BrandingValue -Name $Field
        $New = $Selected[$Field]
        $OldText = if ($null -eq $Old) { 'not set' } else { "'$Old'" }
        if ($New -eq 'Not Configured') {
            if ($null -eq $Old) { continue }
            Remove-ItemProperty -Path $BrandingKey -Name $Field -Force
            Write-Log "$Field (old value: $OldText)" 'Removed'
        }
        else {
            if ($null -ne $Old -and $Old -ceq $New) { continue }
            $null = New-ItemProperty -Path $BrandingKey -Name $Field -Value $New -PropertyType String -Force
            Write-Log "$Field set to '$New' (old value: $OldText)" 'Set'
        }
        $Changed++
    }
    Write-Log "Done. $Changed of $($Selected.Count) entries changed."
    exit 0
}
catch {
    if (Test-Path -Path $LogFolder) { Write-Log $_.Exception.Message 'Error' } else { Write-Output "[Error] $($_.Exception.Message)" }
    exit 1
}
