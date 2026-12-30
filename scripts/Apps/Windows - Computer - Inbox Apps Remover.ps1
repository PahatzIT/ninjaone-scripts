<#
.SYNOPSIS
    Removes selected inbox apps of Windows 11.

.DESCRIPTION
    Removes apps that come with Windows.
    Every app has its own field in NinjaOne:
      - "Remove":     removes the app for all existing users and prevents
                      that new users get it.
      - "Keep":       the app is left as it is. It is not reinstalled if
                      it is already missing.
      - Empty field:  same as "Keep".

    All input is checked first. If one entry is invalid, nothing is
    removed. The script can run again at any time, apps that are already
    gone are skipped. It must run as System or as administrator.

    Calculator, Camera, Media Player, Paint, Photos and Snipping Tool
    always stay and therefore have no field.

    Exit codes: 0 = all selected apps are gone, 1 = at least one error.
    The log is written to C:\Windows\Logs\NinjaOne-Scripts.

.PARAMETER BingSearch
    Remove or Keep. Package: Microsoft.BingSearch

.PARAMETER Clipchamp
    Remove or Keep. Package: Clipchamp.Clipchamp

.PARAMETER Clock
    Remove or Keep. Package: Microsoft.WindowsAlarms

.PARAMETER Copilot
    Remove or Keep. Package: Microsoft.Copilot

.PARAMETER DevHome
    Remove or Keep. Package: Microsoft.Windows.DevHome

.PARAMETER FeedbackHub
    Remove or Keep. Package: Microsoft.WindowsFeedbackHub

.PARAMETER GetHelp
    Remove or Keep. Package: Microsoft.GetHelp

.PARAMETER MicrosoftStore
    Remove or Keep. Package: Microsoft.WindowsStore, Microsoft.StorePurchaseApp

.PARAMETER News
    Remove or Keep. Package: Microsoft.BingNews

.PARAMETER Outlook
    Remove or Keep. Package: Microsoft.OutlookForWindows

.PARAMETER PhoneLink
    Remove or Keep. Package: Microsoft.YourPhone

.PARAMETER PowerAutomate
    Remove or Keep. Package: Microsoft.PowerAutomateDesktop

.PARAMETER QuickAssist
    Remove or Keep. Package: MicrosoftCorporationII.QuickAssist

.PARAMETER SolitaireCollection
    Remove or Keep. Package: Microsoft.MicrosoftSolitaireCollection

.PARAMETER Terminal
    Remove or Keep. Package: Microsoft.WindowsTerminal

.PARAMETER ToDo
    Remove or Keep. Package: Microsoft.Todos

.PARAMETER Weather
    Remove or Keep. Package: Microsoft.BingWeather

.PARAMETER WidgetsPlatformRuntime
    Remove or Keep. Package: Microsoft.WidgetsPlatformRuntime

.PARAMETER XboxApp
    Remove or Keep. Package: Microsoft.GamingApp

.PARAMETER XboxComponents
    Remove or Keep. Package: Microsoft.XboxGamingOverlay, Microsoft.XboxIdentityProvider, Microsoft.Xbox.TCUI, Microsoft.XboxSpeechToTextOverlay

.NOTES
    Author:     Nico Pahatz (gipahani)
    Version:    26.12.1
    Created:    2026-12-30
    Updated:    2026-12-30
    Company:    PahatzIT e.U.

.CHANGELOG
    2026-12-30 - 26.12.1 - Initial version of the script.

.EXAMPLES
    .\Remove-InboxApps.ps1 -Clipchamp "Remove"
    Removes only this app, all other apps are kept.
#>

[CmdletBinding()]
param (
    [string]$BingSearch,
    [string]$Clipchamp,
    [string]$Clock,
    [string]$Copilot,
    [string]$DevHome,
    [string]$FeedbackHub,
    [string]$GetHelp,
    [string]$MicrosoftStore,
    [string]$News,
    [string]$Outlook,
    [string]$PhoneLink,
    [string]$PowerAutomate,
    [string]$QuickAssist,
    [string]$SolitaireCollection,
    [string]$Terminal,
    [string]$ToDo,
    [string]$Weather,
    [string]$WidgetsPlatformRuntime,
    [string]$XboxApp,
    [string]$XboxComponents
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$LogFolder = Join-Path $env:SystemRoot 'Logs\NinjaOne-Scripts'
$LogFile = Join-Path $LogFolder 'Inbox-Apps-Remover.log'

# Field = package names of the app
$Apps = [ordered]@{
    BingSearch             = 'Microsoft.BingSearch'
    Clipchamp              = 'Clipchamp.Clipchamp'
    Clock                  = 'Microsoft.WindowsAlarms'
    Copilot                = 'Microsoft.Copilot'
    DevHome                = 'Microsoft.Windows.DevHome'
    FeedbackHub            = 'Microsoft.WindowsFeedbackHub'
    GetHelp                = 'Microsoft.GetHelp'
    MicrosoftStore         = 'Microsoft.WindowsStore', 'Microsoft.StorePurchaseApp'
    News                   = 'Microsoft.BingNews'
    Outlook                = 'Microsoft.OutlookForWindows'
    PhoneLink              = 'Microsoft.YourPhone'
    PowerAutomate          = 'Microsoft.PowerAutomateDesktop'
    QuickAssist            = 'MicrosoftCorporationII.QuickAssist'
    SolitaireCollection    = 'Microsoft.MicrosoftSolitaireCollection'
    Terminal               = 'Microsoft.WindowsTerminal'
    ToDo                   = 'Microsoft.Todos'
    Weather                = 'Microsoft.BingWeather'
    WidgetsPlatformRuntime = 'Microsoft.WidgetsPlatformRuntime'
    XboxApp                = 'Microsoft.GamingApp'
    XboxComponents         = 'Microsoft.XboxGamingOverlay', 'Microsoft.XboxIdentityProvider', 'Microsoft.Xbox.TCUI', 'Microsoft.XboxSpeechToTextOverlay'
}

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

function Get-InstalledApp {
    # Returns the app if any user has it installed. Packages that are only
    # staged, or already marked for removal, belong to no user.
    param ([string]$PackageName)

    Get-AppxPackage -AllUsers -Name $PackageName | Where-Object {
        @($_.PackageUserInformation | Where-Object { "$($_.InstallState)" -match '^Installed$' }).Count -gt 0
    }
}

function Get-ProvisionedApp {
    # Returns the app if new users would get it.
    param ([string]$PackageName)

    Get-AppxProvisionedPackage -Online | Where-Object { $_.DisplayName -eq $PackageName }
}

function Remove-InboxApp {
    # Removes one app. Returns Removed, Missing or Failed.
    param ([string]$PackageName, [System.Collections.Generic.List[string]]$Messages)

    $Provisioned = @(Get-ProvisionedApp -PackageName $PackageName)
    $Installed = @(Get-InstalledApp -PackageName $PackageName)
    if ($Provisioned.Count -eq 0 -and $Installed.Count -eq 0) { return 'Missing' }

    # New users first, so that a sign-in during the run does not bring the app back.
    foreach ($Package in $Provisioned) {
        try { $null = Remove-AppxProvisionedPackage -Online -PackageName $Package.PackageName }
        catch { $Messages.Add("New users: $($_.Exception.Message)") }
    }
    # -AllUsers works on the parent package: the bundle first, then what is left.
    foreach ($Type in 'Bundle', 'Main') {
        foreach ($Package in @(Get-AppxPackage -AllUsers -Name $PackageName -PackageTypeFilter $Type)) {
            if ($Package.NonRemovable) { $Messages.Add('Windows marks this app as not removable.'); continue }
            try { Remove-AppxPackage -Package $Package.PackageFullName -AllUsers }
            catch { $Messages.Add("Existing users: $($_.Exception.Message)") }
        }
    }

    # The result counts, not the messages of the single steps.
    $Left = @(Get-ProvisionedApp -PackageName $PackageName).Count + @(Get-InstalledApp -PackageName $PackageName).Count
    if ($Left -eq 0) { return 'Removed' }
    return 'Failed'
}

#region Checks
$Identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$IsAdministrator = ([Security.Principal.WindowsPrincipal]$Identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $IsAdministrator) {
    Write-Output '[Error] The script must run as System or as administrator.'
    exit 1
}

if (-not (Test-Path -Path $LogFolder)) { $null = New-Item -Path $LogFolder -ItemType Directory -Force }

$Selected = New-Object System.Collections.Generic.List[string]
$Invalid = 0
foreach ($Field in $Apps.Keys) {
    $Value = Get-FieldValue -Name $Field -BoundParameters $PSBoundParameters
    if ($Value -eq 'Remove') { $Selected.Add($Field) }
    elseif ($Value -and $Value -ne 'Keep') {
        Write-Log "${Field}: '$Value' is not valid. Use Remove or Keep." 'Error'
        $Invalid++
    }
}
if ($Invalid -gt 0) {
    Write-Log 'Nothing was removed.' 'Error'
    exit 1
}
#endregion

#region Removal
Write-Log "Inbox Apps Remover: $($Selected.Count) of $($Apps.Count) fields are set to Remove."
$Count = @{ Removed = 0; Missing = 0; Failed = 0 }
foreach ($Field in $Selected) {
    foreach ($PackageName in $Apps[$Field]) {
        $Messages = New-Object System.Collections.Generic.List[string]
        try { $Result = Remove-InboxApp -PackageName $PackageName -Messages $Messages }
        catch {
            $Result = 'Failed'
            $Messages.Add($_.Exception.Message)
        }

        $Count[$Result]++
        switch ($Result) {
            'Removed' { Write-Log "$Field ($PackageName)" 'Removed' }
            'Missing' { Write-Log "$Field ($PackageName) is not installed." 'Skipped' }
            'Failed'  { Write-Log "$Field ($PackageName) could not be removed completely. $(($Messages | Select-Object -Unique) -join ' ')" 'Error' }
        }
    }
}

Write-Log "Done. Packages removed: $($Count.Removed), already missing: $($Count.Missing), errors: $($Count.Failed)."
if ($Count.Failed -gt 0) { exit 1 }
exit 0
#endregion
