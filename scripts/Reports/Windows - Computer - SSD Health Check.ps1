<#
.SYNOPSIS
    Checks the health and the wear of all SSDs.

.DESCRIPTION
    Reads the health data of the internal and external SSDs and changes
    nothing. The output is used by a condition in NinjaOne:
      - "[Alert]":  an SSD is worn, reports errors or is not healthy.
    Exit codes: 0 = done, 1 = error.
    The log is written to C:\Windows\Logs\NinjaOne-Scripts.

.PARAMETER WearLimit
    Alert from this wear in percent, 100 = used up. Empty = 80.

.PARAMETER WriteErrorLimit
    Alert from this number of write errors. Empty = 1.

.NOTES
    Author:     Nico Pahatz (gipahani)
    Version:    26.12.1
    Created:    2026-12-30
    Updated:    2026-12-30
    Company:    PahatzIT e.U.

.CHANGELOG
    2026-12-30 - 26.12.1 - Initial version of the script.

.EXAMPLES
    .\SSD-Health-Check.ps1 -WearLimit "90"
    Runs the script with this setting.
#>

[CmdletBinding()]
param (
    [string]$WearLimit,
    [string]$WriteErrorLimit
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$InputParameters = $PSBoundParameters
$LogFolder = Join-Path $env:SystemRoot 'Logs\NinjaOne-Scripts'
$LogFile = Join-Path $LogFolder 'SSD-Health-Check.log'

function Write-Log {
    param ([string]$Message, [string]$Level = 'Info')

    $Line = "[$Level] $Message"
    # Write-Host keeps log lines out of the return values of functions.
    Write-Host $Line
    Add-Content -Path $LogFile -Value "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $Line" -Encoding UTF8
}

function Get-FieldValue {
    # NinjaOne passes script variables as environment variables.
    param ([string]$Name)

    if ($InputParameters.ContainsKey($Name)) { return "$($InputParameters[$Name])".Trim() }
    return "$([Environment]::GetEnvironmentVariable($Name))".Trim()
}

try {
    $Identity = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
    if (-not $Identity.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'The script must run as System or as administrator.' }
    if (-not (Test-Path -Path $LogFolder)) { $null = New-Item -Path $LogFolder -ItemType Directory -Force }

    function Get-Limit {
        param ([string]$Name, [int]$Default, [int]$Maximum)

        $Text = Get-FieldValue -Name $Name
        if (-not $Text) { return $Default }
        $Number = 0
        if (-not [int]::TryParse($Text, [ref]$Number) -or $Number -lt 1 -or $Number -gt $Maximum) { throw "${Name}: '$Text' is not valid. Use a whole number from 1 to $Maximum." }
        return $Number
    }

    $MaxWear = Get-Limit -Name 'WearLimit' -Default 80 -Maximum 100
    $MaxErrors = Get-Limit -Name 'WriteErrorLimit' -Default 1 -Maximum 1000000
    $Disks = @(Get-PhysicalDisk | Where-Object { "$($_.MediaType)" -eq 'SSD' -or "$($_.BusType)" -eq 'NVMe' })
    if ($Disks.Count -eq 0) { Write-Log 'No SSD was found.'; exit 0 }

    foreach ($Disk in $Disks) {
        $Data = $null
        try { $Data = $Disk | Get-StorageReliabilityCounter } catch { Write-Log "$($Disk.FriendlyName): $($_.Exception.Message)" 'Warning' }
        $Problems = @(
            if ("$($Disk.HealthStatus)" -ne 'Healthy') { "Windows reports the state $($Disk.HealthStatus)" }
            if ($Data -and $null -ne $Data.Wear -and $Data.Wear -ge $MaxWear) { "wear has reached the limit of $MaxWear%" }
            if ($Data -and $null -ne $Data.WriteErrorsTotal -and $Data.WriteErrorsTotal -ge $MaxErrors) { "write errors have reached the limit of $MaxErrors" }
        )
        $Wear = if ($Data -and $null -ne $Data.Wear) { "$($Data.Wear)%" } else { 'not reported' }
        $Errors = if ($Data -and $null -ne $Data.WriteErrorsTotal) { "$($Data.WriteErrorsTotal)" } else { 'not reported' }
        $Text = "$($Disk.FriendlyName), $([math]::Round($Disk.Size / 1GB)) GB, health: $($Disk.HealthStatus), wear: $Wear, write errors: $Errors"
        if ($Problems.Count -gt 0) { Write-Log "$Text. Problem: $($Problems -join ', ')." 'Alert' } else { Write-Log "$Text." 'OK' }
    }
    exit 0
}
catch {
    if (Test-Path -Path $LogFolder) { Write-Log $_.Exception.Message 'Error' } else { Write-Host "[Error] $($_.Exception.Message)" }
    exit 1
}
