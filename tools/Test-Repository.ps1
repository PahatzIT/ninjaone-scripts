<#
.SYNOPSIS
    Checks the scripts and manifests of this repository.

.DESCRIPTION
    Checks the syntax of every script, the checksums, the number of fields,
    the field names and the limits of NinjaOne. Nothing is changed and no
    script of the library is executed.

.NOTES
    Author:     Nico Pahatz (gipahani)
    Version:    26.12.1
    Created:    2026-12-30
    Updated:    2026-12-30
    Company:    PahatzIT e.U.

.CHANGELOG
    2026-12-30 - 26.12.1 - Initial version of the script.

.EXAMPLES
    .\tools\Test-Repository.ps1
    Checks everything and returns exit code 1 if there is a problem.
#>

[CmdletBinding()]
param ()

$ErrorActionPreference = 'Stop'

$Root = Split-Path -Path $PSScriptRoot -Parent
$Problems = New-Object System.Collections.Generic.List[string]
$Names = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
$Hasher = [Security.Cryptography.SHA256]::Create()
$Count = 0

$Index = [IO.File]::ReadAllText((Join-Path $Root 'index.json')) | ConvertFrom-Json
foreach ($Entry in $Index.categories) {
    $Manifest = [IO.File]::ReadAllText((Join-Path $Root $Entry.manifest)) | ConvertFrom-Json
    if (@($Manifest.scripts).Count -ne $Entry.scripts) { $Problems.Add("$($Entry.category): wrong number of scripts") }
    if ($Manifest.category.Length -gt 50) { $Problems.Add("$($Entry.category): category name is too long") }
    foreach ($Script in $Manifest.scripts) {
        $Count++
        $Path = Join-Path $Root $Script.file
        if (-not (Test-Path -LiteralPath $Path)) { $Problems.Add("$($Script.name): file is missing"); continue }
        if (-not $Names.Add($Script.name)) { $Problems.Add("$($Script.name): name is used twice") }

        $Code = [IO.File]::ReadAllText($Path).Replace("`r`n", "`n")
        $Hash = -join ($Hasher.ComputeHash([Text.Encoding]::UTF8.GetBytes($Code)) | ForEach-Object { $_.ToString('x2') })
        if ($Hash -ne $Script.sha256) { $Problems.Add("$($Script.name): checksum is different") }

        $Tokens = $null
        $Errors = $null
        $Ast = [Management.Automation.Language.Parser]::ParseInput($Code, [ref]$Tokens, [ref]$Errors)
        if ($Errors.Count -gt 0) { $Problems.Add("$($Script.name): $($Errors[0].Message)"); continue }

        $Parameters = @($Ast.ParamBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath })
        $Fields = @($Script.variables)
        if ($Fields.Count -lt 1 -or $Fields.Count -gt 20) { $Problems.Add("$($Script.name): $($Fields.Count) fields") }
        if (($Parameters -join ',') -ne (@($Fields | ForEach-Object { $_.parameter }) -join ',')) { $Problems.Add("$($Script.name): fields and parameters are different") }
        foreach ($Field in $Fields) {
            if ($Field.name.Replace(' ', '') -ne $Field.parameter) { $Problems.Add("$($Script.name): field name does not fit: $($Field.name)") }
            if ("$($Field.description)$($Field.options -join '')" -match '[&|;$<>!`]') { $Problems.Add("$($Script.name): character is not allowed: $($Field.name)") }
        }
    }
}

if ($Count -ne $Index.scripts) { $Problems.Add("Index says $($Index.scripts) scripts, found $Count") }
$Problems | ForEach-Object { Write-Output "[Error] $_" }
Write-Output "[Info] $Count scripts checked, $($Problems.Count) problems."
if ($Problems.Count -gt 0) { exit 1 }
