<#
.SYNOPSIS
    Shows a popup window to all signed-in users.

.DESCRIPTION
    The window stays in front and shows a message with one or two buttons.
    The answer of the user is written to the log and to NinjaOne.
    "Restart Reminder" has ready-made texts. The right button restarts the
    computer after 60 seconds, the left button only closes the window.
    "Offboarding Notice" tells the user that the management ends on the first
    day of the next month. It stops when the registry value OffboardingDate
    (text, yyyy-MM-dd) exists in HKLM\SOFTWARE\NinjaOne-Scripts.
    For texts in two languages write: German text {en} English text.
    The language of Windows decides. {br} = new line, {date} = first day of
    the next month, {phone} and {email} = contact fields.
    Set the timeout of the script longer than "Close After Minutes".

    The script runs as System. Characters that NinjaOne does not allow:
    {amp} {pipe} {semicolon} {dollar} {lt} {gt} {excl}

    Exit codes: 0 = done or nobody is signed in, 1 = error.
    The log is written to C:\Windows\Logs\NinjaOne-Scripts.

.PARAMETER MessageType
    Own Message, Restart Reminder, Offboarding Notice.
    Own Message is the default. The other two have ready-made texts that can be changed.

.PARAMETER Title
    Headline. Two languages: German {en} English.

.PARAMETER Message
    Text of the message. {br} = new line. Two languages: German {en} English.

.PARAMETER RightButtonText
    OK is the default. Two languages: German {en} English.

.PARAMETER RightButtonCommand
    Command that runs as the user after a click. Not for Restart Reminder.

.PARAMETER LeftButtonText
    Empty = no left button. Two languages: German {en} English.

.PARAMETER LeftButtonCommand
    Command that runs as the user after a click.

.PARAMETER ContactPhone
    For Offboarding Notice or {phone} in own texts.

.PARAMETER ContactEmail
    For Offboarding Notice or {email} in own texts.

.PARAMETER CloseAfterMinutes
    Time limit from 1 to 1440 minutes. 8 is the default.

.PARAMETER WhenTimeIsUp
    Close Window, Click Right Button, Click Left Button.
    Close Window is the default.

.PARAMETER UserCanClose
    Yes, No.
    No blocks the X of the window, the user has to click a button. Yes is the default.

.PARAMETER Logo
    Address with https:// or path of a png or jpg file. Empty = company name as text.

.NOTES
    Author:     Nico Pahatz (gipahani)
    Version:    26.12.1
    Created:    2026-12-30
    Updated:    2026-12-30
    Company:    PahatzIT e.U.

.CHANGELOG
    2026-12-30 - 26.12.1 - Initial version of the script.

.EXAMPLES
    .\Display-Popup.ps1 -Message "Hallo {en} Hello"
    Shows the message in the language of the user.
#>

[CmdletBinding()]
param (
    [string]$MessageType,
    [string]$Title,
    [string]$Message,
    [string]$RightButtonText,
    [string]$RightButtonCommand,
    [string]$LeftButtonText,
    [string]$LeftButtonCommand,
    [string]$ContactPhone,
    [string]$ContactEmail,
    [string]$CloseAfterMinutes,
    [string]$WhenTimeIsUp,
    [string]$UserCanClose,
    [string]$Logo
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

#region Window for the user
$UserScript = @'
$ErrorActionPreference = 'SilentlyContinue'
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
$Data = Get-Content -Path (Join-Path $PSScriptRoot 'Data.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$Language = if ([Globalization.CultureInfo]::CurrentUICulture.TwoLetterISOLanguageName -eq 'de') { 'De' } else { 'En' }

$Window = [Windows.Markup.XamlReader]::Parse(@"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="520" SizeToContent="Height" WindowStartupLocation="CenterScreen" ResizeMode="NoResize"
        Topmost="True" ShowActivated="False" FontFamily="Segoe UI" Background="#FFFFFF">
  <StackPanel Margin="28,24,28,24">
    <Image x:Name="Logo" MaxHeight="80" MaxWidth="260" HorizontalAlignment="Left" Margin="0,0,0,14" Visibility="Collapsed"/>
    <TextBlock x:Name="Company" Foreground="#5F5F5F" FontSize="13"/>
    <TextBlock x:Name="Heading" FontSize="22" FontWeight="SemiBold" Foreground="#1B1B1B" TextWrapping="Wrap" Margin="0,4,0,0"/>
    <ScrollViewer MaxHeight="420" VerticalScrollBarVisibility="Auto" Margin="0,12,0,0">
      <TextBlock x:Name="Body" FontSize="15" Foreground="#333333" TextWrapping="Wrap"/>
    </ScrollViewer>
    <TextBlock x:Name="Time" FontSize="12" Foreground="#5F5F5F" TextWrapping="Wrap" Margin="0,18,0,0"/>
    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,18,0,0">
      <Button x:Name="Left" MinWidth="110" Padding="14,6" FontSize="14" Visibility="Collapsed"/>
      <Button x:Name="Right" MinWidth="110" Padding="14,6" Margin="10,0,0,0" FontSize="14"/>
    </StackPanel>
  </StackPanel>
</Window>
"@)
$Ui = @{}
foreach ($Name in 'Logo', 'Company', 'Heading', 'Body', 'Time', 'Left', 'Right') { $Ui[$Name] = $Window.FindName($Name) }
$Window.Title = $Data.Company
$Ui.Company.Text = $Data.Company
$Ui.Heading.Text = $Data.Title.$Language
$Ui.Body.Text = $Data.Text.$Language
$Ui.Right.Content = $Data.Right.$Language
if ($Data.Left.$Language) { $Ui.Left.Content = $Data.Left.$Language; $Ui.Left.Visibility = 'Visible' }
if ($Data.Logo) {
    $Ui.Logo.Source = New-Object Windows.Media.Imaging.BitmapImage([Uri]$Data.Logo)
    $Ui.Logo.Visibility = 'Visible'
    $Ui.Company.Visibility = 'Collapsed'
}

# 10 = right button, 11 = left button, 12 = closed, 13 = time is up, 14 and 15 = clicked by the time limit
$State = @{ Code = 0; End = (Get-Date).AddMinutes($Data.Minutes) }
$Finish = { param ($Code) $State.Code = $Code; $Window.Close() }
$Ui.Right.Add_Click({ & $Finish 10 })
$Ui.Left.Add_Click({ & $Finish 11 })
$Window.Add_Closing({
        if ($State.Code -ne 0) { return }
        if ($Data.CanClose) { $State.Code = 12 } else { $_.Cancel = $true }
    })
$Format = switch ("$Language-$($Data.TimeUp)") {
    'De-Close Window' { 'Dieses Fenster schlie&szlig;t sich in {0}.' }
    'En-Close Window' { 'This window closes in {0}.' }
    'De-Click Right Button' { '&bdquo;{1}&ldquo; wird in {0} automatisch ausgew&auml;hlt.' }
    'En-Click Right Button' { '&ldquo;{1}&rdquo; is selected automatically in {0}.' }
    'De-Click Left Button' { '&bdquo;{2}&ldquo; wird in {0} automatisch ausgew&auml;hlt.' }
    'En-Click Left Button' { '&ldquo;{2}&rdquo; is selected automatically in {0}.' }
}
$Format = [Net.WebUtility]::HtmlDecode($Format)
$Tick = {
    $Rest = $State.End - (Get-Date)
    if ($Rest.TotalSeconds -le 0) { & $Finish @{ 'Close Window' = 13; 'Click Right Button' = 14; 'Click Left Button' = 15 }[$Data.TimeUp]; return }
    $Clock = '{0}:{1:00}' -f [int][math]::Floor($Rest.TotalMinutes), $Rest.Seconds
    $Ui.Time.Text = $Format -f $Clock, $Data.Right.$Language, $Data.Left.$Language
}
$Timer = New-Object Windows.Threading.DispatcherTimer
$Timer.Interval = [TimeSpan]::FromSeconds(1)
$Timer.Add_Tick($Tick)
& $Tick
$Timer.Start()
$null = $Window.ShowDialog()
$Timer.Stop()

$Command = if ($State.Code -in 10, 14) { $Data.RightCommand } elseif ($State.Code -in 11, 15) { $Data.LeftCommand } else { '' }
if ($Command) { Start-Process -FilePath "$env:SystemRoot\System32\cmd.exe" -ArgumentList "/c $Command" -WindowStyle Hidden }
exit $State.Code
'@
#endregion

#region Main
try {
    $Identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    if ($Identity.User.Value -ne 'S-1-5-18') { throw 'The script must run as System.' }
    if (-not (Test-Path -Path $LogFolder)) { $null = New-Item -Path $LogFolder -ItemType Directory -Force }

    # Read and check the input
    $Kind = Get-Choice -Name 'MessageType' -Options 'Own Message', 'Restart Reminder', 'Offboarding Notice' -Default 'Own Message'
    $IsReminder = $Kind -eq 'Restart Reminder'
    $Phone = Get-FieldValue -Name 'ContactPhone'
    $Mail = Get-FieldValue -Name 'ContactEmail'
    $IsNotice = $Kind -eq 'Offboarding Notice'
    if ($IsNotice -and (Test-Offboarded)) { Write-Log 'The computer is already offboarded, no notice is shown.'; exit 0 }
    if ($IsNotice -and -not $Phone -and -not $Mail) { throw 'Offboarding Notice needs Contact Phone or Contact Email. Nothing was shown.' }
    $Defaults = if ($IsNotice) {
        $Contact = @(if ($Phone) { @{ De = 'Telefon: {phone}'; En = 'Phone: {phone}' } }; if ($Mail) { @{ De = 'E-Mail: {email}'; En = 'Email: {email}' } })
        @{
            Title = 'Offboarding am {date} {en} Offboarding on {date}'
            Text  = "Dieses Ger&auml;t wird ab dem {date} nicht mehr von $CompanyName betreut (Offboarding).`n`nBis dahin erh&auml;lt es von $CompanyName bereits keine Updates und keine Wartung mehr.`n`nIst das ein Irrtum oder gibt es Fragen? Bitte $CompanyName kontaktieren:`n$(($Contact | ForEach-Object { $_.De }) -join "`n") {en} " +
            "$CompanyName will stop managing this device on {date} (offboarding).`n`nUntil then, it already gets no updates and no maintenance from $CompanyName.`n`nIs this a mistake or do you have questions? Please contact $CompanyName`:`n$(($Contact | ForEach-Object { $_.En }) -join "`n")"
            Right = 'OK'
            Left  = ''
        }
    }
    elseif ($IsReminder) {
        @{
            Title = 'Neustart erforderlich {en} Restart required'
            Text  = 'Das Ger&auml;t muss neu gestartet werden, damit Updates fertig installiert werden. Bitte vorher alle Arbeiten speichern. {en} The device has to be restarted to finish installing updates. Please save your work first.'
            Right = 'Jetzt neu starten {en} Restart now'
            Left  = 'Sp&auml;ter {en} Later'
        }
    }
    else { @{ Title = "Nachricht von $CompanyName {en} Message from $CompanyName"; Text = ''; Right = 'OK'; Left = '' } }
    $Body = Get-FieldValue -Name 'Message' -Default (ConvertFrom-Html $Defaults.Text)
    if (-not $Body) { throw 'Message is empty. Nothing was shown.' }
    $LimitText = Get-FieldValue -Name 'CloseAfterMinutes' -Default '8'
    if ($LimitText -notmatch '^\d{1,4}$' -or [int]$LimitText -lt 1 -or [int]$LimitText -gt 1440) { throw 'Close After Minutes: use a number from 1 to 1440.' }
    $Data = @{
        Company      = $CompanyName
        Title        = Split-Language (Get-FieldValue -Name 'Title' -Default (ConvertFrom-Html $Defaults.Title))
        Text         = Split-Language $Body
        Right        = Split-Language (Get-FieldValue -Name 'RightButtonText' -Default (ConvertFrom-Html $Defaults.Right))
        Left         = Split-Language (Get-FieldValue -Name 'LeftButtonText' -Default (ConvertFrom-Html $Defaults.Left))
        RightCommand = Get-FieldValue -Name 'RightButtonCommand'
        LeftCommand  = Get-FieldValue -Name 'LeftButtonCommand'
        Minutes      = [int]$LimitText
        TimeUp       = Get-Choice -Name 'WhenTimeIsUp' -Options 'Close Window', 'Click Right Button', 'Click Left Button' -Default 'Close Window'
        CanClose     = (Get-Choice -Name 'UserCanClose' -Options 'Yes', 'No' -Default 'Yes') -eq 'Yes'
        Logo         = ''
    }
    if ($IsReminder -and $Data.RightCommand) { throw 'Right Button Command cannot be used with Restart Reminder, the right button restarts the computer.' }
    if (-not $Data.Left.De -and ($Data.LeftCommand -or $Data.TimeUp -eq 'Click Left Button')) { throw 'The left button needs a text.' }

    $Sids = @(Get-SignedInSid)
    # Right after the sign-in, the desktop needs a moment.
    for ($Try = 1; $Try -le 12 -and $Sids.Count -eq 0; $Try++) { Start-Sleep -Seconds 5; $Sids = @(Get-SignedInSid) }
    if ($Sids.Count -eq 0) { Write-Log 'No user is signed in, nothing was shown.'; exit 0 }
    $null = New-Item -Path $WorkFolder -ItemType Directory -Force
    $Data.Logo = Save-Image -Source (Get-FieldValue -Name 'Logo') -Folder $WorkFolder

    Write-Log "Showing the popup '$($Data.Title.De)' for up to $($Data.Minutes) minutes."
    $Restart = $false
    $Problems = 0
    foreach ($Result in Invoke-UserScript -Sids $Sids -Script $UserScript -Data $Data -Minutes ($Data.Minutes + 2)) {
        $Answer = switch ($Result.Code) {
            10 { "clicked '$($Data.Right.De)'" }
            11 { "clicked '$($Data.Left.De)'" }
            12 { 'closed the window' }
            13 { 'did not answer, the time was up' }
            14 { "did not answer, '$($Data.Right.De)' was selected automatically" }
            15 { "did not answer, '$($Data.Left.De)' was selected automatically" }
        }
        if (-not $Answer) { $Problems++; Write-Log "$($Result.User): no result (code $($Result.Code))." 'Warning'; continue }
        Write-Log "$($Result.User) $Answer." 'Answer'
        if ($Result.Code -in 10, 14) { $Restart = $true }
    }
    if ($IsReminder -and $Restart) {
        $Process = Start-Process -FilePath "$env:SystemRoot\System32\shutdown.exe" -ArgumentList "/r /t 60 /c `"$($CompanyName.Replace('"', '')): Neustart / Restart`"" -Wait -PassThru -WindowStyle Hidden
        if ($Process.ExitCode -ne 0) { throw "The restart could not be started (exit code $($Process.ExitCode))." }
        Write-Log 'The computer restarts in 60 seconds.' 'Restart'
    }
    if ($Problems -gt 0) { throw "$Problems users gave no result. The window may not have been shown." }
    exit 0
}
catch {
    if (Test-Path -Path $LogFolder) { Write-Log $_.Exception.Message 'Error' } else { Write-Host "[Error] $($_.Exception.Message)" }
    exit 1
}
finally { Clear-Work }
#endregion
