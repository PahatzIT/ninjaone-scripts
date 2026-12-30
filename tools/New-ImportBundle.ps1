<#
.SYNOPSIS
    Creates one import file for NinjaOne from the scripts of this repository.

.DESCRIPTION
    Collects the scripts of the selected categories with name, description,
    category and fields in one JSON file. The importer
    (tools/ninjaone-ui-importer.js) reads this file.

    Script names can get a prefix. The company name and the log folder can
    be changed. The files in the repository stay untouched.

.PARAMETER Category
    Categories to include, for example 'Notifications'.
    Use -List to see all of them.

.PARAMETER All
    Includes all categories.

.PARAMETER List
    Only shows the available categories.

.PARAMETER NamePrefix
    Text in front of every script name, for example 'Contoso - '.

.PARAMETER CompanyName
    Sender name in the popup and the notification.

.PARAMETER LogFolderName
    Folder below C:\Windows\Logs for the log files.

.PARAMETER OutputPath
    Path of the new file.

.NOTES
    Author:     Nico Pahatz (gipahani)
    Version:    26.12.1
    Created:    2026-12-30
    Updated:    2026-12-30
    Company:    PahatzIT e.U.

.CHANGELOG
    2026-12-30 - 26.12.1 - Initial version of the script.

.EXAMPLES
    .\tools\New-ImportBundle.ps1 -List
    Shows all categories.

    .\tools\New-ImportBundle.ps1 -All -CompanyName 'Contoso' -NamePrefix 'Contoso - '
    Creates an import file with all scripts and own names.
#>

[CmdletBinding()]
param (
    [string[]]$Category,
    [switch]$All,
    [switch]$List,
    [string]$NamePrefix = '',
    [string]$CompanyName = 'My Company',
    [string]$LogFolderName = 'NinjaOne-Scripts',
    [string]$OutputPath
)

$ErrorActionPreference = 'Stop'

$DefaultLogFolder = 'Logs\NinjaOne-Scripts'
$DefaultCompany = "`$CompanyName = 'My Company'"
$MaximumNameLength = 150
$Root = Split-Path -Path $PSScriptRoot -Parent
if (-not $OutputPath) { $OutputPath = Join-Path $Root 'import-bundle.json' }

function Get-Text {
    # Reads a UTF-8 file without changing it.
    param ([string]$Path)

    return [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8)
}

$Index = Get-Text -Path (Join-Path $Root 'index.json') | ConvertFrom-Json
$Prefix = $Index.categoryPrefix
$Available = @($Index.categories | ForEach-Object { $_.category.Substring($Prefix.Length) })

if ($List -or (-not $All -and -not $Category)) {
    Write-Output '[Info] Available categories:'
    $Index.categories | ForEach-Object { [pscustomobject]@{ Category = $_.category.Substring($Prefix.Length); Scripts = $_.scripts; Fields = $_.fields } } | Format-Table -AutoSize | Out-String -Width 100
    return
}

if ($LogFolderName -notmatch '^[A-Za-z0-9][A-Za-z0-9 _.-]{0,60}$') { throw 'LogFolderName may only contain letters, digits, spaces and _ . -' }
if (-not $CompanyName.Trim() -or $CompanyName -match '["`$\r\n]') { throw 'CompanyName is empty or contains a character that is not allowed.' }
if ($NamePrefix -match '[&|;$<>!`]') { throw 'NamePrefix contains a character that is not allowed.' }
$Unknown = @($Category | Where-Object { $_ -and $_ -notin $Available })
if ($Unknown.Count -gt 0) { throw "Unknown category: $($Unknown -join ', '). Use -List." }

$Selected = @($Index.categories | Where-Object { $All -or $_.category.Substring($Prefix.Length) -in $Category })
$Scripts = foreach ($Entry in $Selected) {
    $Manifest = Get-Text -Path (Join-Path $Root $Entry.manifest) | ConvertFrom-Json
    foreach ($Script in $Manifest.scripts) {
        $Name = "$NamePrefix$($Script.name)"
        if ($Name.Length -gt $MaximumNameLength) { throw "Name is longer than $MaximumNameLength characters: $Name" }
        [pscustomobject]@{
            name        = $Name
            category    = $Manifest.category
            description = $Script.description.Replace($DefaultLogFolder, "Logs\$LogFolderName")
            code        = (Get-Text -Path (Join-Path $Root $Script.file)).Replace("`r`n", "`n").Replace($DefaultLogFolder, "Logs\$LogFolderName").Replace($DefaultCompany, "`$CompanyName = '$($CompanyName.Replace("'", "''"))'")
            variables   = @($Script.variables)
        }
    }
}

$Bundle = [pscustomobject]@{ schema = 1; version = $Index.version; scripts = @($Scripts) }
$Json = $Bundle | ConvertTo-Json -Depth 8 -Compress
[IO.File]::WriteAllText($OutputPath, $Json, (New-Object Text.UTF8Encoding($false)))
Write-Output "[Info] $(@($Scripts).Count) scripts in $($Selected.Count) categories saved: $OutputPath"
