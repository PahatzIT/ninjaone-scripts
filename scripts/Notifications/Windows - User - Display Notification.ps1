<#
.SYNOPSIS
    Sends a Windows notification to all signed-in users.

.DESCRIPTION
    The notification appears at the edge of the screen and stays in the
    notification center. The sender is the company name.
    "Offboarding Notice" has a ready-made text with the first day of the next
    month. It stops when the registry value OffboardingDate
    (text, yyyy-MM-dd) exists in HKLM\SOFTWARE\NinjaOne-Scripts.
    For texts in two languages write: German text {en} English text.
    The language of Windows decides. {br} = new line, {date} = first day of
    the next month, {phone} and {email} = contact fields.

    The script runs as System. Characters that NinjaOne does not allow:
    {amp} {pipe} {semicolon} {dollar} {lt} {gt} {excl}

    Exit codes: 0 = done or nobody is signed in, 1 = error.
    The log is written to C:\Windows\Logs\NinjaOne-Scripts.

.PARAMETER MessageType
    Own Message, Offboarding Notice.
    Own Message is the default. The text of the notice can be changed.

.PARAMETER Title
    Headline, up to 64 characters. Two languages: German {en} English.

.PARAMETER Message
    Text of the message, up to 200 characters. Two languages: German {en} English.

.PARAMETER ContactPhone
    For Offboarding Notice or {phone} in own texts.

.PARAMETER ContactEmail
    For Offboarding Notice or {email}. The notice shows the phone number first.

.PARAMETER Important
    Yes, No.
    Yes is also shown during Do Not Disturb and stays until it is closed. No is the default.

.PARAMETER SnoozeTimesInMinutes
    Up to 5 numbers separated by commas, for example 15, 60, 240. Empty = no snooze.

.PARAMETER Image
    Address with https:// or path of a png or jpg file.

.PARAMETER ImageStyle
    Icon, Round Icon, Large Image.
    Icon is the default. Large Image is best with 364 x 180 pixels.

.NOTES
    Author:     Nico Pahatz (gipahani)
    Version:    26.12.1
    Created:    2026-12-30
    Updated:    2026-12-30
    Company:    PahatzIT e.U.

.CHANGELOG
    2026-12-30 - 26.12.1 - Initial version of the script.

.EXAMPLES
    .\Display-Notification.ps1 -Message "Hallo {en} Hello"
    Shows the message in the language of the user.
#>

[CmdletBinding()]
param (
    [string]$MessageType,
    [string]$Title,
    [string]$Message,
    [string]$ContactPhone,
    [string]$ContactEmail,
    [string]$Important,
    [string]$SnoozeTimesInMinutes,
    [string]$Image,
    [string]$ImageStyle
)

# Shown as the sender. Change it to your company.
$CompanyName = 'My Company'

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$InputParameters = $PSBoundParameters
$LogFolder = Join-Path $env:SystemRoot 'Logs\NinjaOne-Scripts'
$LogFile = Join-Path $LogFolder 'User-Messages.log'
# Users can read this folder, but not write to it.
$WorkFolder = Join-Path $env:SystemRoot "NinjaOne-Message_$PID"
$TaskPrefix = "NinjaOne-Message-$PID"

#region Functions
function Write-Log {
    param ([string]$Text, [string]$Level = 'Info')

    $Line = "[$Level] $Text"
    # Write-Host keeps log lines out of the return values of functions.
    Write-Host $Line
    Add-Content -Path $LogFile -Value "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $Line" -Encoding UTF8
}

function Get-FieldValue {
    # NinjaOne passes script variables as environment variables.
    param ([string]$Name, [string]$Default)

    $Value = if ($InputParameters.ContainsKey($Name)) { "$($InputParameters[$Name])".Trim() } else { "$([Environment]::GetEnvironmentVariable($Name))".Trim() }
    if (-not $Value) { return $Default }
    $Tokens = @{ '{amp}' = '&'; '{pipe}' = '|'; '{semicolon}' = ';'; '{dollar}' = '$'; '{lt}' = '<'; '{gt}' = '>'; '{excl}' = '!'; '{br}' = "`n" }
    foreach ($Token in $Tokens.Keys) { $Value = $Value.Replace($Token, $Tokens[$Token]) }
    return $Value
}

function Get-Choice {
    # Reads a dropdown and checks the value.
    param ([string]$Name, [string[]]$Options, [string]$Default)

    $Value = Get-FieldValue -Name $Name -Default $Default
    if ($Options -notcontains $Value) { throw "${Name}: '$Value' is not valid. Use $($Options -join ', ')." }
    return $Value
}

function Split-Language {
    # "German {en} English". Without {en}, everyone gets the same text.
    param ([string]$Text)

    $Parts = @($Text -split '\s*\{en\}\s*', 2)
    if ($Parts.Count -lt 2 -or -not $Parts[1]) { $Parts = $Parts[0], $Parts[0] }
    if (-not $Parts[0]) { $Parts[0] = $Parts[1] }
    $Day = Get-OffboardingDate
    $Dates = $Day.ToString('d. MMMM yyyy', [Globalization.CultureInfo]'de-DE'), $Day.ToString('MMMM d, yyyy', [Globalization.CultureInfo]'en-US')
    $Texts = foreach ($Index in 0, 1) { "$($Parts[$Index])".Replace('{date}', $Dates[$Index]).Replace('{phone}', $Phone).Replace('{email}', $Mail) }
    return @{ De = $Texts[0]; En = $Texts[1] }
}

function Get-OffboardingDate {
    # The offboarding runs on the first day of a month.
    $Today = (Get-Date).Date
    if ($Today.Day -eq 1) { return $Today }
    return $Today.AddDays(1 - $Today.Day).AddMonths(1)
}

function Test-Offboarded {
    # Write this value when a computer is offboarded, then the notices stop.
    # Format: yyyy-MM-dd, it counts for 60 days.
    $Date = (Get-ItemProperty -Path 'HKLM:\SOFTWARE\NinjaOne-Scripts' -ErrorAction SilentlyContinue).OffboardingDate
    return [bool]($Date -and [datetime]::ParseExact($Date, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture) -gt (Get-Date).AddDays(-60))
}

function Save-Image {
    # Copies or downloads an image and returns its new path.
    param ([string]$Source, [string]$Folder)

    if (-not $Source) { return '' }
    $File = Join-Path $Folder 'Image.tmp'
    if ($Source -match '^https://') {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -Uri $Source -OutFile $File -UseBasicParsing -TimeoutSec 60
    }
    elseif (Test-Path -LiteralPath $Source -PathType Leaf) { Copy-Item -LiteralPath $Source -Destination $File -Force }
    else { throw "Image: '$Source' was not found. Use an address with https:// or the path of a file." }
    $Extension = switch -Regex ([BitConverter]::ToString([IO.File]::ReadAllBytes($File)[0..3])) { '^FF-D8-FF' { '.jpg' } '^89-50-4E-47' { '.png' } }
    if (-not $Extension) { Remove-Item -LiteralPath $File -Force; throw 'Image: only png and jpg files are possible.' }
    # The name changes with the content, because Windows caches images.
    $Target = Join-Path $Folder "Image_$((Get-FileHash -LiteralPath $File).Hash.Substring(0, 12))$Extension"
    Move-Item -LiteralPath $File -Destination $Target -Force
    return $Target
}

function Get-SignedInSid {
    # Every signed-in user has an Explorer process.
    $Sids = foreach ($Process in @(Get-CimInstance -ClassName Win32_Process -Filter "Name = 'explorer.exe'")) {
        "$((Invoke-CimMethod -InputObject $Process -MethodName GetOwnerSid -ErrorAction SilentlyContinue).Sid)"
    }
    return @($Sids | Where-Object { $_ -match '^S-1-(5-21|12-1)-' } | Sort-Object -Unique)
}

function Invoke-UserScript {
    # Runs a script for all signed-in users. Returns the exit code per user.
    param ([string[]]$Sids, [string]$Script, [hashtable]$Data, [int]$Minutes)

    Set-Content -Path (Join-Path $WorkFolder 'User.ps1') -Value $Script -Encoding UTF8
    Set-Content -Path (Join-Path $WorkFolder 'Data.json') -Value ($Data | ConvertTo-Json -Depth 4) -Encoding UTF8
    $Quote = [char]34
    $Program = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $TaskAction = New-ScheduledTaskAction -Execute $Program -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File $Quote$(Join-Path $WorkFolder 'User.ps1')$Quote"
    $Settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero)
    foreach ($Sid in $Sids) {
        $Principal = New-ScheduledTaskPrincipal -UserId $Sid -LogonType Interactive -RunLevel Limited
        $null = Register-ScheduledTask -TaskName "$TaskPrefix-$Sid" -Action $TaskAction -Principal $Principal -Settings $Settings -Force
        Start-ScheduledTask -TaskName "$TaskPrefix-$Sid"
    }
    $Limit = (Get-Date).AddMinutes($Minutes)
    do {
        Start-Sleep -Seconds 2
        $Running = @(Get-ScheduledTask -TaskName "$TaskPrefix-*" | Where-Object { "$($_.State)" -in 'Running', 'Queued' })
    } while ($Running.Count -gt 0 -and (Get-Date) -lt $Limit)
    foreach ($Sid in $Sids) {
        $Name = try { (New-Object Security.Principal.SecurityIdentifier($Sid)).Translate([Security.Principal.NTAccount]).Value } catch { $Sid }
        [pscustomobject]@{ User = $Name; Code = (Get-ScheduledTaskInfo -TaskName "$TaskPrefix-$Sid").LastTaskResult }
    }
}

function Clear-Work {
    # Removes the tasks and files of this run and old ones of cancelled runs.
    Get-ScheduledTask -TaskName "$TaskPrefix-*" -ErrorAction SilentlyContinue | ForEach-Object {
        Stop-ScheduledTask -InputObject $_ -ErrorAction SilentlyContinue
        Unregister-ScheduledTask -InputObject $_ -Confirm:$false -ErrorAction SilentlyContinue
    }
    Get-ScheduledTask -TaskName 'NinjaOne-Message-*' -ErrorAction SilentlyContinue | Where-Object { "$($_.State)" -ne 'Running' } | Unregister-ScheduledTask -Confirm:$false -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $WorkFolder -Recurse -Force -ErrorAction SilentlyContinue
    Get-ChildItem -Path $env:SystemRoot -Directory -Filter 'NinjaOne-Message_*' | Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-2) } | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
}

function ConvertFrom-Html {
    # The built-in texts use HTML codes, so umlauts work with every encoding.
    param ([string]$Text)

    return [Net.WebUtility]::HtmlDecode($Text)
}
#endregion

#region Notification for the user
$UserScript = @'
$ErrorActionPreference = 'Stop'
try {
    $Data = Get-Content -Path (Join-Path $PSScriptRoot 'Data.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $Language = if ([Globalization.CultureInfo]::CurrentUICulture.TwoLetterISOLanguageName -eq 'de') { 'De' } else { 'En' }
    $null = [Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
    $null = [Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom, ContentType = WindowsRuntime]
    if ($Data.IsImportant) {
        # Allows this sender to show important notifications during Do Not Disturb.
        $Key = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings\$($Data.AppId)"
        if (-not (Test-Path -Path $Key)) { $null = New-Item -Path $Key -Force }
        $null = New-ItemProperty -Path $Key -Name 'AllowUrgentNotifications' -Value 1 -PropertyType DWord -Force
    }
    $Xml = New-Object Windows.Data.Xml.Dom.XmlDocument
    $Xml.LoadXml($Data.Xml.$Language)
    $Notifier = [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($Data.AppId)
    $Setting = "$($Notifier.Setting)"
    $Toast = New-Object Windows.UI.Notifications.ToastNotification($Xml)
    # The same tag replaces the last notice, so they do not pile up.
    if ($Data.Tag) { $Toast.Tag = $Data.Tag; $Toast.Group = 'Notices' }
    $Notifier.Show($Toast)
    # Windows needs a moment before the program ends.
    Start-Sleep -Seconds 3
    # 20 = sent, 21 = the user or a policy has turned notifications off
    if ($Setting -like 'Disabled*') { exit 21 }
    exit 20
}
catch { exit 22 }
'@
#endregion

#region Main
try {
    $Identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    if ($Identity.User.Value -ne 'S-1-5-18') { throw 'The script must run as System.' }
    if (-not (Test-Path -Path $LogFolder)) { $null = New-Item -Path $LogFolder -ItemType Directory -Force }

    # Read and check the input
    $Phone = Get-FieldValue -Name 'ContactPhone'
    $Mail = Get-FieldValue -Name 'ContactEmail'
    $IsNotice = (Get-Choice -Name 'MessageType' -Options 'Own Message', 'Offboarding Notice' -Default 'Own Message') -eq 'Offboarding Notice'
    if ($IsNotice -and (Test-Offboarded)) { Write-Log 'The computer is already offboarded, no notice is sent.'; exit 0 }
    $Contact = if ($Phone) { '{phone}' } else { '{email}' }
    if ($IsNotice -and -not $Phone -and -not $Mail) { throw 'Offboarding Notice needs Contact Phone or Contact Email. Nothing was sent.' }
    $Defaults = if ($IsNotice) {
        @{
            Title = 'Offboarding am {date} {en} Offboarding on {date}'
            Text  = "Dieses Ger&auml;t erh&auml;lt von $CompanyName derzeit keine Updates mehr und wird am {date} offboarded. Fragen: $Contact {en} This device currently gets no updates from $CompanyName and will be offboarded on {date}. Questions: $Contact"
        }
    }
    else { @{ Title = "Nachricht von $CompanyName {en} Message from $CompanyName"; Text = '' } }
    $Head = Split-Language (Get-FieldValue -Name 'Title' -Default $Defaults.Title)
    $Body = Split-Language (Get-FieldValue -Name 'Message' -Default (ConvertFrom-Html $Defaults.Text))
    if (-not $Body.De) { throw 'Message is empty. Nothing was sent.' }
    $IsImportant = (Get-Choice -Name 'Important' -Options 'Yes', 'No' -Default 'No') -eq 'Yes'
    $Style = Get-Choice -Name 'ImageStyle' -Options 'Icon', 'Round Icon', 'Large Image' -Default 'Icon'
    $SnoozeText = Get-FieldValue -Name 'SnoozeTimesInMinutes'
    $Snooze = @($SnoozeText -split '[,\s]+' | Where-Object { $_ })
    if (@($Snooze | Where-Object { $_ -notmatch '^\d{1,4}$' -or [int]$_ -lt 1 -or [int]$_ -gt 1440 }).Count -gt 0 -or $Snooze.Count -gt 5) {
        throw 'Snooze Times In Minutes: use up to 5 numbers from 1 to 1440, separated by commas.'
    }
    foreach ($Item in @(@('Title', $Head, 64), @('Message', $Body, 200))) {
        if ($Item[1].De.Length -gt $Item[2] -or $Item[1].En.Length -gt $Item[2]) { Write-Log "$($Item[0]) is longer than $($Item[2]) characters. Windows may cut it off." 'Warning' }
    }

    $Sids = @(Get-SignedInSid)
    if ($Sids.Count -eq 0) { Write-Log 'No user is signed in, nothing was sent.'; exit 0 }
    $null = New-Item -Path $WorkFolder -ItemType Directory -Force

    # The image must stay, because the notification stays in the notification center.
    $ImageFolder = Join-Path $env:SystemRoot 'NinjaOne-Scripts\Notifications'
    $null = New-Item -Path $ImageFolder -ItemType Directory -Force
    $Image = Save-Image -Source (Get-FieldValue -Name 'Image') -Folder $ImageFolder
    Get-ChildItem -Path $ImageFolder -File | Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-60) -and $_.FullName -ne $Image } | Remove-Item -Force -ErrorAction SilentlyContinue

    # Sender name for all users
    $AppId = "$($CompanyName -replace '[^A-Za-z0-9]', '').Support"
    $AppKey = "HKLM:\SOFTWARE\Classes\AppUserModelId\$AppId"
    if (-not (Test-Path -Path $AppKey)) { $null = New-Item -Path $AppKey -Force }
    $null = New-ItemProperty -Path $AppKey -Name 'DisplayName' -Value $CompanyName -PropertyType String -Force

    $Documents = @{}
    foreach ($Code in 'De', 'En') {
        $Escaped = @($Head[$Code], $Body[$Code], $(if ($Image) { ([Uri]$Image).AbsoluteUri } else { '' })) | ForEach-Object { [Security.SecurityElement]::Escape($_) }
        $Visual = "<text>$($Escaped[0])</text><text>$($Escaped[1])</text>"
        if ($Image) {
            $Place = @{ 'Icon' = 'placement="appLogoOverride"'; 'Round Icon' = 'placement="appLogoOverride" hint-crop="circle"'; 'Large Image' = 'placement="hero"' }[$Style]
            $Visual += "<image $Place src=`"$($Escaped[2])`"/>"
        }
        $Buttons = ''
        if ($Snooze.Count -gt 0) {
            $Unit = @{ De = 'Minuten'; En = 'minutes' }[$Code]
            $Choices = ($Snooze | ForEach-Object { "<selection id=`"$_`" content=`"$_ $Unit`"/>" }) -join ''
            # Empty names are filled in by Windows in the language of the user.
            $Buttons = "<actions><input id=`"time`" type=`"selection`" defaultInput=`"$($Snooze[0])`">$Choices</input>" +
            '<action activationType="system" arguments="snooze" hint-inputId="time" content=""/><action activationType="system" arguments="dismiss" content=""/></actions>'
        }
        $Scenario = if ($IsImportant) { ' scenario="urgent"' } elseif ($Snooze.Count -gt 0) { ' scenario="reminder"' } else { '' }
        $Documents[$Code] = "<toast$Scenario><visual><binding template=`"ToastGeneric`">$Visual</binding></visual>$Buttons</toast>"
        $null = [xml]$Documents[$Code]
    }

    $Problems = 0
    $Data = @{ AppId = $AppId; Tag = $(if ($IsNotice) { 'Offboarding' } else { '' }); IsImportant = $IsImportant; Xml = $Documents }
    foreach ($Result in Invoke-UserScript -Sids $Sids -Script $UserScript -Data $Data -Minutes 3) {
        switch ($Result.Code) {
            20 { Write-Log "$($Result.User): the notification was sent." 'Sent' }
            21 { $Problems++; Write-Log "$($Result.User): notifications are turned off." 'Warning' }
            default { $Problems++; Write-Log "$($Result.User): the notification failed (code $($Result.Code))." 'Warning' }
        }
    }
    if ($Problems -gt 0) { throw "$Problems of $($Sids.Count) users did not get the notification." }
    exit 0
}
catch {
    if (Test-Path -Path $LogFolder) { Write-Log $_.Exception.Message 'Error' } else { Write-Host "[Error] $($_.Exception.Message)" }
    exit 1
}
finally { Clear-Work }
#endregion
