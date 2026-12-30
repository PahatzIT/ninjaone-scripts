<#
.SYNOPSIS
    Customizes the taskbar, Snap and File Explorer of Windows 11.

.DESCRIPTION
    Sets the options for all existing users and for new users. The
    settings are the same as in the Settings app, so users can still
    change them afterwards. An empty field is not touched.

    Taskbar Position needs Windows 11 24H2 or 25H2 with the updates from
    August 27, 2026 or newer. The search box is only shown if the taskbar
    is at the top or at the bottom.

    All input is checked first. If one entry is invalid, nothing is
    changed. The old values are written to the log.

    Exit codes: 0 = done, 1 = error.
    The log is written to C:\Windows\Logs\NinjaOne-Scripts.

.PARAMETER TaskbarAlignment
    Left or Center.

.PARAMETER TaskbarPosition
    Bottom, Top, Left or Right.

.PARAMETER ShowSecondsInTaskbar
    On or Off.

.PARAMETER ShowBatteryPercentageInTaskbar
    On or Off.

.PARAMETER SearchButton
    Hide, Icon Only, Icon and Label or Search Box.

.PARAMETER TaskView
    Show or Hide.

.PARAMETER ShareWindowFromTaskbar
    On or Off.

.PARAMETER ShowSnapLayoutsAtTopOfScreen
    On or Off. Snap layouts that appear when a window is moved to the top.

.PARAMETER ShowTickBoxesInExplorer
    On or Off.

.PARAMETER ShowFileExtensions
    On or Off.

.PARAMETER RestartExplorer
    Yes or No. Yes applies the changes at once for signed-in users. Open
    Explorer windows are closed. No applies them at the next sign-in.

.NOTES
    Author:     Nico Pahatz (gipahani)
    Version:    26.12.1
    Created:    2026-12-30
    Updated:    2026-12-30
    Company:    PahatzIT e.U.

.CHANGELOG
    2026-12-30 - 26.12.1 - Initial version of the script.

.EXAMPLES
    .\Set-UiCustomization.ps1 -TaskbarAlignment "Left" -RestartExplorer "Yes"
    Moves the taskbar icons to the left and restarts Explorer.
#>

[CmdletBinding()]
param (
    [string]$TaskbarAlignment,
    [string]$TaskbarPosition,
    [string]$ShowSecondsInTaskbar,
    [string]$ShowBatteryPercentageInTaskbar,
    [string]$SearchButton,
    [string]$TaskView,
    [string]$ShareWindowFromTaskbar,
    [string]$ShowSnapLayoutsAtTopOfScreen,
    [string]$ShowTickBoxesInExplorer,
    [string]$ShowFileExtensions,
    [string]$RestartExplorer
)

$ErrorActionPreference = 'Stop'

$LogFolder = Join-Path $env:SystemRoot 'Logs\NinjaOne-Scripts'
$LogFile = Join-Path $LogFolder 'UI-Customization.log'

# Field = registry key, value name and the number for each option
$Advanced = 'Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
$Search = 'Software\Microsoft\Windows\CurrentVersion\Search'
$Settings = [ordered]@{
    TaskbarAlignment               = @{ Key = $Advanced; Name = 'TaskbarAl'; Options = @{ 'Left' = 0; 'Center' = 1 } }
    TaskbarPosition                = @{ Key = $Advanced; Name = 'TaskbarLocation'; Options = @{ 'Left' = 0; 'Top' = 1; 'Right' = 2; 'Bottom' = 3 } }
    ShowSecondsInTaskbar           = @{ Key = $Advanced; Name = 'ShowSecondsInSystemClock'; Options = @{ 'On' = 1; 'Off' = 0 } }
    ShowBatteryPercentageInTaskbar = @{ Key = $Advanced; Name = 'IsBatteryPercentageEnabled'; Options = @{ 'On' = 1; 'Off' = 0 } }
    SearchButton                   = @{ Key = $Search; Name = 'SearchboxTaskbarMode'; Options = @{ 'Hide' = 0; 'Icon Only' = 1; 'Search Box' = 2; 'Icon and Label' = 3 } }
    TaskView                       = @{ Key = $Advanced; Name = 'ShowTaskViewButton'; Options = @{ 'Show' = 1; 'Hide' = 0 } }
    ShareWindowFromTaskbar         = @{ Key = $Advanced; Name = 'TaskbarSn'; Options = @{ 'On' = 1; 'Off' = 0 } }
    ShowSnapLayoutsAtTopOfScreen   = @{ Key = $Advanced; Name = 'EnableSnapBar'; Options = @{ 'On' = 1; 'Off' = 0 } }
    ShowTickBoxesInExplorer        = @{ Key = $Advanced; Name = 'AutoCheckSelect'; Options = @{ 'On' = 1; 'Off' = 0 } }
    ShowFileExtensions             = @{ Key = $Advanced; Name = 'HideFileExt'; Options = @{ 'On' = 0; 'Off' = 1 } }
}

#region Helper functions
function Write-Log {
    param ([string]$Message, [string]$Level = 'Info')

    $Line = "[$Level] $Message"
    Write-Output $Line
    Add-Content -Path $LogFile -Value "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $Line" -Encoding UTF8
}

function Get-FieldValue {
    # NinjaOne passes script variables as environment variables.
    param ([string]$Name, [hashtable]$BoundParameters)

    $Value = if ($BoundParameters.ContainsKey($Name)) { $BoundParameters[$Name] } else { [Environment]::GetEnvironmentVariable($Name) }
    return "$Value".Trim()
}

function Get-UserHive {
    # Lists all real user profiles and the default profile for new users.
    $ProfileList = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList'
    foreach ($Entry in Get-ChildItem -Path $ProfileList | Where-Object { $_.PSChildName -match '^S-1-(5-21|12-1)-[\d-]+$' }) {
        $Path = [Environment]::ExpandEnvironmentVariables("$($Entry.GetValue('ProfileImagePath'))")
        if ($Path) { [pscustomobject]@{ Label = Split-Path -Path $Path -Leaf; Sid = $Entry.PSChildName; File = Join-Path $Path 'NTUSER.DAT' } }
    }
    $DefaultPath = [Environment]::ExpandEnvironmentVariables("$((Get-Item -Path $ProfileList).GetValue('Default'))")
    [pscustomobject]@{ Label = 'New users'; Sid = ''; File = Join-Path $DefaultPath 'NTUSER.DAT' }
}

function Invoke-RegCommand {
    # Loads or unloads a hive with reg.exe and returns the exit code.
    param ([string[]]$Arguments)

    return (Start-Process -FilePath "$env:SystemRoot\System32\reg.exe" -ArgumentList $Arguments -Wait -PassThru -WindowStyle Hidden).ExitCode
}
#endregion

#region Registry access
function Get-RegistryEntry {
    # Returns the value, or nothing if it does not exist.
    param ([string]$Key, [string]$ValueName)

    $SubKey = $RegistryRoot.OpenSubKey("$KeyPrefix$Key")
    if ($null -eq $SubKey) { return }
    try { return $SubKey.GetValue($ValueName, $null) } finally { $SubKey.Dispose() }
}

function Set-RegistryEntry {
    param ([string]$Key, [string]$ValueName, [int]$Data)

    $SubKey = $RegistryRoot.CreateSubKey("$KeyPrefix$Key")
    try { $SubKey.SetValue($ValueName, $Data, [Microsoft.Win32.RegistryValueKind]::DWord) } finally { $SubKey.Dispose() }
}
#endregion

#region Apply functions
function Set-UserSetting {
    # Writes the selected settings to one user profile.
    param ([string]$Label)

    $Changed = 0
    foreach ($Field in $Selected.Keys) {
        $Setting = $Settings[$Field]
        $Number = $Setting.Options[$Selected[$Field]]
        $Old = Get-RegistryEntry -Key $Setting.Key -ValueName $Setting.Name
        if ($null -ne $Old -and "$Old" -eq "$Number") { continue }
        Set-RegistryEntry -Key $Setting.Key -ValueName $Setting.Name -Data $Number
        $OldText = if ($null -eq $Old) { 'not set' } else { "$Old" }
        Write-Log "${Label}: $Field set to $($Selected[$Field]) ($($Setting.Name): $OldText -> $Number)" 'Set'
        $Changed++
    }
    Write-Log "${Label}: $Changed settings changed."
}

function Restart-UserExplorer {
    # Windows starts Explorer again by itself after it was ended this way.
    $Running = @(Get-Process -Name 'explorer' -ErrorAction SilentlyContinue)
    if ($Running.Count -eq 0) { Write-Log 'No user is signed in, Explorer does not need a restart.'; return }
    $Sessions = @($Running | Select-Object -ExpandProperty SessionId | Sort-Object -Unique)
    $OldIds = @($Running | Select-Object -ExpandProperty Id)
    $Running | Stop-Process -Force -ErrorAction SilentlyContinue

    $Missing = $Sessions
    for ($Try = 1; $Try -le 20 -and $Missing.Count -gt 0; $Try++) {
        Start-Sleep -Seconds 1
        $Back = @(Get-Process -Name 'explorer' -ErrorAction SilentlyContinue | Where-Object { $OldIds -notcontains $_.Id } | Select-Object -ExpandProperty SessionId)
        $Missing = @($Sessions | Where-Object { $Back -notcontains $_ })
    }
    if ($Missing.Count -gt 0) { throw "Explorer did not start again in session $($Missing -join ', '). The user has to sign out and in again." }
    Write-Log "Explorer was restarted for $($Sessions.Count) signed-in users."
}
#endregion

#region Main
$Mutex = $null
$HasMutex = $false
try {
    $Identity = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
    if (-not $Identity.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Administrator rights are required. Run the script as System. Nothing was changed.'
    }

    if (-not (Test-Path -Path $LogFolder)) { $null = New-Item -Path $LogFolder -ItemType Directory -Force }

    # Read and check the input
    $Selected = [ordered]@{}
    $Problems = New-Object System.Collections.Generic.List[string]
    foreach ($Field in $Settings.Keys) {
        $Value = Get-FieldValue -Name $Field -BoundParameters $PSBoundParameters
        if (-not $Value) { continue }
        if ($Settings[$Field].Options.ContainsKey($Value)) { $Selected[$Field] = $Value }
        else { $Problems.Add("${Field}: '$Value' is not valid. Use $(($Settings[$Field].Options.Keys | Sort-Object) -join ', ').") }
    }
    $Restart = Get-FieldValue -Name 'RestartExplorer' -BoundParameters $PSBoundParameters
    if ($Restart -and $Restart -notin 'Yes', 'No') { $Problems.Add("RestartExplorer: '$Restart' is not valid. Use Yes or No.") }
    if ($Problems.Count -gt 0) { throw "Nothing was changed. $($Problems -join ' ')" }
    if ($Selected.Count -eq 0) { throw 'No setting was selected. Nothing was changed.' }

    # Only one script may load user profiles at the same time.
    $Mutex = New-Object System.Threading.Mutex($false, 'Global\NinjaOne-UserProfiles')
    try { $HasMutex = $Mutex.WaitOne([TimeSpan]::FromMinutes(15)) } catch [System.Threading.AbandonedMutexException] { $HasMutex = $true }
    if (-not $HasMutex) { throw 'Another script for user settings is still running. Nothing was changed.' }

    Write-Log "Windows 11 UI Customization: $($Selected.Count) settings selected."
    $RegistryRoot = [Microsoft.Win32.RegistryKey]::OpenBaseKey('Users', 'Registry64')
    $LoadedSids = @($RegistryRoot.GetSubKeyNames())
    $Failed = 0
    foreach ($UserHive in Get-UserHive) {
        $MountName = $UserHive.Sid
        $IsMounted = $false
        try {
            if (-not $UserHive.Sid -or $LoadedSids -notcontains $UserHive.Sid) {
                if (-not (Test-Path -LiteralPath $UserHive.File)) { Write-Log "$($UserHive.Label): no profile data, skipped."; continue }
                $MountName = "NinjaOne_$PID"
                if ((Invoke-RegCommand -Arguments 'load', "HKU\$MountName", "`"$($UserHive.File)`"") -ne 0) { throw 'the profile could not be loaded, it may be in use.' }
                $IsMounted = $true
            }
            $KeyPrefix = "$MountName\"
            Set-UserSetting -Label $UserHive.Label
        }
        catch {
            $Failed++
            Write-Log "$($UserHive.Label): $($_.Exception.Message)" 'Warning'
        }
        finally {
            if ($IsMounted) {
                for ($Try = 1; $Try -le 5; $Try++) {
                    [GC]::Collect(); [GC]::WaitForPendingFinalizers()
                    if ((Invoke-RegCommand -Arguments 'unload', "HKU\$MountName") -eq 0) { $IsMounted = $false; break }
                    Start-Sleep -Seconds 1
                }
                if ($IsMounted) { $Failed++; Write-Log "$($UserHive.Label): the profile could not be unloaded. It is free again after a restart." 'Warning' }
            }
        }
        if ($IsMounted) { break }
    }

    if ($Restart -eq 'Yes') { Restart-UserExplorer }
    else { Write-Log 'Signed-in users see all changes after they sign in again.' }
    if ($Failed -gt 0) { throw "$Failed profiles could not be processed. See the warnings above." }
    Write-Log 'Done.'
    exit 0
}
catch {
    if (Test-Path -Path $LogFolder) { Write-Log $_.Exception.Message 'Error' } else { Write-Output "[Error] $($_.Exception.Message)" }
    exit 1
}
finally {
    if ($Mutex) { if ($HasMutex) { $Mutex.ReleaseMutex() }; $Mutex.Dispose() }
}
#endregion
