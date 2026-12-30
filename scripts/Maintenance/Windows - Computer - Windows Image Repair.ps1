<#
.SYNOPSIS
    Checks and repairs the Windows system files (DISM and SFC).

.DESCRIPTION
    Check Health is fast and only reads the stored state. Scan Health
    searches for damage and takes several minutes. Restore Health also
    repairs the damage with files from Windows Update.
    The computer is never restarted.
    Exit codes: 0 = done, 1 = error.
    The log is written to C:\Windows\Logs\NinjaOne-Scripts.

.PARAMETER Action
    Check Health, Scan Health, Restore Health.
    What is done with the Windows image.

.PARAMETER SystemFileCheck
    Yes, No.
    Also runs sfc /scannow afterwards. No is the default.

.PARAMETER ComponentCleanup
    Yes, No.
    Also removes old versions of updates to free up space. No is the default.

.NOTES
    Author:     Nico Pahatz (gipahani)
    Version:    26.12.1
    Created:    2026-12-30
    Updated:    2026-12-30
    Company:    PahatzIT e.U.

.CHANGELOG
    2026-12-30 - 26.12.1 - Initial version of the script.

.EXAMPLES
    .\Windows-Image-Repair.ps1 -Action "Scan Health"
    Runs the script with this setting.
#>

[CmdletBinding()]
param (
    [string]$Action,
    [string]$SystemFileCheck,
    [string]$ComponentCleanup
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$InputParameters = $PSBoundParameters
$LogFolder = Join-Path $env:SystemRoot 'Logs\NinjaOne-Scripts'
$LogFile = Join-Path $LogFolder 'Windows-Image-Repair.log'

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

    $Action = Get-FieldValue -Name 'Action'
    $Parameters = @{ Online = $true; NoRestart = $true }
    switch ($Action) {
        'Check Health'   { $Parameters.CheckHealth = $true }
        'Scan Health'    { $Parameters.ScanHealth = $true }
        'Restore Health' { $Parameters.RestoreHealth = $true }
        default          { throw "Action: '$Action' is not valid. Use Check Health, Scan Health or Restore Health. Nothing was changed." }
    }
    Write-Log "$Action was started."
    $Image = Repair-WindowsImage @Parameters
    $State = "$($Image.ImageHealthState)"
    Write-Log "Result of the Windows image: $State."
    $RestartNeeded = [bool]$Image.RestartNeeded

    if ((Get-FieldValue -Name 'SystemFileCheck') -eq 'Yes') {
        $null = Invoke-Program -File "$env:SystemRoot\System32\sfc.exe" -Arguments '/scannow'
        if ($ProgramExitCode -eq 0) { Write-Log 'System File Check: no damage is left.' }
        else { Write-Log "System File Check ended with exit code $ProgramExitCode. Details are in C:\Windows\Logs\CBS\CBS.log." 'Warning' }
    }
    if ((Get-FieldValue -Name 'ComponentCleanup') -eq 'Yes') {
        $Cleanup = Repair-WindowsImage -Online -StartComponentCleanup -NoRestart
        $RestartNeeded = $RestartNeeded -or [bool]$Cleanup.RestartNeeded
        Write-Log 'Old versions of updates were removed.'
    }
    if ($RestartNeeded) { Write-Log 'A restart is needed to finish the repair.' 'Restart' }
    if ($State -ne 'Healthy') { throw "The Windows image is not healthy ($State)." }
    Write-Log 'Done.'
    exit 0
}
catch {
    if (Test-Path -Path $LogFolder) { Write-Log $_.Exception.Message 'Error' } else { Write-Host "[Error] $($_.Exception.Message)" }
    exit 1
}
