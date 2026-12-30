<#
.SYNOPSIS
    Searches for tools for remote access.

.DESCRIPTION
    Searches installed programs, services and running processes and changes
    nothing. NinjaOne itself is not reported. Tools that are neither
    installed nor running are not found.
    Exit codes: 0 = nothing found, 1 = at least one tool found or error.
    The log is written to C:\Windows\Logs\NinjaOne-Scripts.

.PARAMETER AllowedTools
    These tools are not reported. Separate them with commas, for example: TeamViewer, AnyDesk.

.NOTES
    Author:     Nico Pahatz (gipahani)
    Version:    26.12.1
    Created:    2026-12-30
    Updated:    2026-12-30
    Company:    PahatzIT e.U.

.CHANGELOG
    2026-12-30 - 26.12.1 - Initial version of the script.

.EXAMPLES
    .\Remote-Access-Tools-Check.ps1 -AllowedTools "TeamViewer"
    Runs the script with this setting.
#>

[CmdletBinding()]
param (
    [string]$AllowedTools
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$InputParameters = $PSBoundParameters
$LogFolder = Join-Path $env:SystemRoot 'Logs\NinjaOne-Scripts'
$LogFile = Join-Path $LogFolder 'Remote-Access-Tools-Check.log'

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

    $Tools = [ordered]@{
        'Action1' = '^Action1'; 'Ammyy Admin' = 'Ammyy'; 'AnyDesk' = 'AnyDesk'; 'Atera' = '^Atera'; 'AweSun' = 'AweSun|Sunlogin'
        'BeyondTrust' = 'Bomgar|BeyondTrust.*(Support|Jump)'; 'Chrome Remote Desktop' = 'Chrome Remote Desktop|^chromoting$|^remoting_host$'
        'Datto RMM' = 'Datto RMM|^CagService$'; 'DWService' = 'DWAgent|DWService'; 'FastViewer' = 'FastViewer'; 'FixMe.IT' = 'FixMe\.?IT'
        'Getscreen.me' = 'Getscreen'; 'GoTo' = 'GoToMyPC|GoToAssist|GoTo Resolve|GoTo Opener|^g2comm'; 'HopToDesk' = 'HopToDesk'
        'Iperius Remote' = 'Iperius ?Remote'; 'ISL Online' = 'ISL (Light|AlwaysOn|Online)'; 'Kaseya' = 'Kaseya'; 'LogMeIn' = 'LogMeIn|^LMI'
        'MeshCentral' = 'Mesh ?Agent|MeshCentral'; 'N-able' = 'Take Control Agent|N-able|BASupSrvc'; 'NetSupport' = 'NetSupport'
        'NoMachine' = 'NoMachine|^nxserver'; 'Parsec' = '^Parsec|^parsecd'; 'pcvisit' = 'pcvisit'; 'Radmin' = 'Radmin|^rserver3$'
        'RealVNC' = 'RealVNC|^VNC (Server|Connect)|^vncserver$'; 'Remote Utilities' = 'Remote Utilities|^rutserv$|^rfusclient$'
        'RustDesk' = 'RustDesk'; 'ScreenConnect' = 'ScreenConnect|ConnectWise Control'; 'Splashtop' = 'Splashtop|^SRService$|^SRManager$'
        'Supremo' = '^Supremo'; 'Syncro' = '^Syncro'; 'Tactical RMM' = 'Tactical ?(RMM|Agent)'; 'TeamViewer' = 'TeamViewer'
        'TigerVNC' = 'TigerVNC|^winvnc4$'; 'TightVNC' = 'TightVNC|^tvnserver$'; 'ToDesk' = '^ToDesk'; 'UltraViewer' = 'UltraViewer'
        'UltraVNC' = 'UltraVNC|^uvnc_service$|^winvnc$'; 'Zoho Assist' = 'Zoho ?Assist|^ZohoURS'
    }
    $Allowed = @((Get-FieldValue -Name 'AllowedTools') -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    foreach ($Name in $Allowed) { if (@($Tools.Keys) -notcontains $Name) { Write-Log "The allowed tool '$Name' is not in the list of this script. Known tools: $(@($Tools.Keys) -join ', ')." 'Warning' } }

    $Keys = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*', 'Registry::HKEY_USERS\*\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
    $Items = @(
        Get-ItemProperty -Path $Keys -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName } | ForEach-Object { [pscustomobject]@{ Kind = 'program'; Names = @("$($_.DisplayName)"); Text = "$($_.DisplayName) $($_.DisplayVersion)" } }
        Get-Service -ErrorAction SilentlyContinue | ForEach-Object { [pscustomobject]@{ Kind = 'service'; Names = @("$($_.Name)", "$($_.DisplayName)"); Text = "$($_.DisplayName) ($($_.Status))" } }
        Get-Process | ForEach-Object { [pscustomobject]@{ Kind = 'process'; Names = @("$($_.ProcessName)"); Text = $(if ($_.Path) { $_.Path } else { $_.ProcessName }) } }
    )
    $Found = 0
    foreach ($Tool in $Tools.Keys) {
        $Hits = @($Items | Where-Object { @($_.Names -match $Tools[$Tool]).Count -gt 0 })
        if ($Hits.Count -eq 0) { continue }
        $Text = "$Tool - $(@($Hits | ForEach-Object { "$($_.Kind): $($_.Text.Trim())" } | Select-Object -Unique) -join '; ')"
        if ($Allowed -contains $Tool) { Write-Log $Text 'Allowed' } else { Write-Log $Text 'Found'; $Found++ }
    }
    if ($Found -gt 0) { throw "$Found tools for remote access found that are not allowed." }
    Write-Log 'No tools for remote access found that are not allowed.'
    exit 0
}
catch {
    if (Test-Path -Path $LogFolder) { Write-Log $_.Exception.Message 'Error' } else { Write-Host "[Error] $($_.Exception.Message)" }
    exit 1
}
