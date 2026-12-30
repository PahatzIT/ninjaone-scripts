<#
.SYNOPSIS
    Lists all members of the local group Administrators.

.DESCRIPTION
    Shows name, type, origin and state of every member and changes nothing.
    Members of groups from a domain or from Entra ID are not resolved.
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
    .\Local-Admins-Report.ps1
    Runs the script.
#>

[CmdletBinding()]
param ()

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$LogFolder = Join-Path $env:SystemRoot 'Logs\NinjaOne-Scripts'
$LogFile = Join-Path $LogFolder 'Local-Admins-Report.log'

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

    $GroupSid = New-Object Security.Principal.SecurityIdentifier('S-1-5-32-544')
    $GroupName = $GroupSid.Translate([Security.Principal.NTAccount]).Value.Split('\')[-1]
    $Group = [ADSI]"WinNT://$env:COMPUTERNAME/$GroupName,group"
    $Members = @(@($Group.Invoke('Members')) | ForEach-Object {
            $Member = [ADSI]$_
            $Sid = ''
            try { $Sid = (New-Object Security.Principal.SecurityIdentifier([byte[]]$Member.objectSid.Value, 0)).Value } catch { $Sid = 'unknown' }
            [pscustomobject]@{ Path = "$($Member.Path)" -replace '^WinNT://', ''; Type = "$($Member.SchemaClassName)"; Sid = $Sid }
        })

    $LocalUsers = @{}
    foreach ($User in Get-LocalUser) { $LocalUsers["$($User.SID)"] = $User }
    Write-Log "$($Members.Count) members in the group $GroupName on $($env:COMPUTERNAME):"
    foreach ($Member in $Members | Sort-Object -Property Path) {
        $Name = $Member.Path.Split('/')[-1]
        $User = $LocalUsers[$Member.Sid]
        $Origin = if ($User) { 'local' } elseif ($Member.Sid -match '^S-1-12-1-') { 'Entra ID' } elseif ($Name -match '^S-1-') { 'deleted account or unknown' } else { $Member.Path.Split('/')[0] }
        $State = if ($User) { if ($User.Enabled) { ', enabled' } else { ', disabled' } } else { '' }
        $Note = if ($Member.Sid -match '-500$') { ', built-in administrator' } else { '' }
        Write-Log "$Name ($($Member.Type), $Origin$State$Note)" 'Admin'
    }
    exit 0
}
catch {
    if (Test-Path -Path $LogFolder) { Write-Log $_.Exception.Message 'Error' } else { Write-Host "[Error] $($_.Exception.Message)" }
    exit 1
}
