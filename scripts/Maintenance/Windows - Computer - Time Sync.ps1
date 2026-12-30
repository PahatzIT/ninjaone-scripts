<#
.SYNOPSIS
    Synchronizes the clock of the computer now.

.DESCRIPTION
    Starts the Windows time service if needed and synchronizes the time with
    the configured time server.
    Exit codes: 0 = done, 1 = error.
    The log is written to C:\Windows\Logs\NinjaOne-Scripts.

.PARAMETER SetTimeServiceToAutomatic
    Yes, No.
    Yes also turns on a disabled time service and starts it with Windows. No is the default.

.NOTES
    Author:     Nico Pahatz (gipahani)
    Version:    26.12.1
    Created:    2026-12-30
    Updated:    2026-12-30
    Company:    PahatzIT e.U.

.CHANGELOG
    2026-12-30 - 26.12.1 - Initial version of the script.

.EXAMPLES
    .\Time-Sync.ps1 -SetTimeServiceToAutomatic "Yes"
    Runs the script with this setting.
#>

[CmdletBinding()]
param (
    [string]$SetTimeServiceToAutomatic
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$InputParameters = $PSBoundParameters
$LogFolder = Join-Path $env:SystemRoot 'Logs\NinjaOne-Scripts'
$LogFile = Join-Path $LogFolder 'Time-Sync.log'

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

function Invoke-Program {
    # Runs a program and returns its output. The exit code is in $ProgramExitCode.
    param ([string]$File, [string[]]$Arguments)

    $ErrorActionPreference = 'Continue'
    $Output = & $File $Arguments 2>&1 | ForEach-Object { "$_" }
    $script:ProgramExitCode = $LASTEXITCODE
    return $Output
}

try {
    $Identity = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
    if (-not $Identity.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'The script must run as System or as administrator.' }
    if (-not (Test-Path -Path $LogFolder)) { $null = New-Item -Path $LogFolder -ItemType Directory -Force }

    $Service = Get-Service -Name 'W32Time'
    if ((Get-FieldValue -Name 'SetTimeServiceToAutomatic') -eq 'Yes') {
        if ("$($Service.StartType)" -ne 'Automatic') { Set-Service -Name 'W32Time' -StartupType Automatic; Write-Log 'The time service starts with Windows now.' 'Set' }
    }
    elseif ("$($Service.StartType)" -eq 'Disabled') { throw 'The time service is disabled. Set the field "Set Time Service to Automatic" to Yes to turn it on.' }
    if ("$($Service.Status)" -ne 'Running') { Start-Service -Name 'W32Time'; Write-Log 'The time service was started.' }

    $Tool = "$env:SystemRoot\System32\w32tm.exe"
    for ($Try = 1; $Try -le 3; $Try++) {
        $Output = @(Invoke-Program -File $Tool -Arguments '/resync', '/rediscover', '/force') -join ' '
        if ($ProgramExitCode -eq 0) { break }
        Write-Log "Try $Try of 3 failed. $Output" 'Warning'
        if ($Try -lt 3) { Start-Sleep -Seconds 15 }
    }
    if ($ProgramExitCode -ne 0) { throw 'The time could not be synchronized.' }
    $Source = @(Invoke-Program -File $Tool -Arguments '/query', '/source') -join ' '
    Write-Log "The time is synchronized. Time server: $($Source.Trim()). Time zone: $((Get-TimeZone).Id). Local time: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')."
    exit 0
}
catch {
    if (Test-Path -Path $LogFolder) { Write-Log $_.Exception.Message 'Error' } else { Write-Host "[Error] $($_.Exception.Message)" }
    exit 1
}
