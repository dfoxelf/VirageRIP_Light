# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
#requires -Version 5.1

<#
.SYNOPSIS
Checks all GUI languages and message formatting.

.DESCRIPTION
Validates localized resources and format placeholders. Checks the stable
bindings used to switch languages and the migration of older preferences.

.EXAMPLE
./Gui/Tests/Test-GuiLocalization.ps1
#>

$ErrorActionPreference='Stop'
$gui=Split-Path $PSScriptRoot -Parent
Import-Module (Join-Path $gui 'Virage.Gui.Localization.psm1') -Force
$messages=(Get-Content (Join-Path $gui 'Locales/messages.json') -Raw -Encoding UTF8 | ConvertFrom-Json).messages
$languages=@(Get-VirageLanguages)
if($languages.Count -ne 27){throw 'Expected 27 application locales'}
$count=0
foreach($language in $languages){
    Set-VirageLanguage $language.Value
    $data=Get-Content (Join-Path $gui ('Locales/'+$language.Value+'.json')) -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach($message in $messages){
        $expected=[string]$data.strings.($message.id)
        $actual=Get-VirageText $message.source
        if($actual -cne $expected){throw ('Resource mismatch: '+$language.Value+' '+$message.id)}
        [void][string]::Format($actual,[object[]]@(1.25,2.5,3.75))
        $count++
    }
}
Set-VirageLanguage 'en'
if((Get-VirageLanguage) -ne 'en-US'){throw 'Legacy English preference migration failed'}
$binding=Get-VirageTextBinding 'Profile 3'
foreach($language in $languages){Set-VirageLanguage $language.Value;if(-not(Get-VirageBoundText $binding).EndsWith('3')){throw 'Resource binding lost dynamic suffix'}}
Set-VirageLanguage 'ru'
if((Get-VirageLanguage) -ne 'ru-RU'){throw 'Legacy Russian preference migration failed'}
Set-VirageLanguage 'unknown'
if((Get-VirageLanguage) -ne 'en-US'){throw 'Unknown language fallback failed'}
[pscustomobject]@{locales=$languages.Count;resourcesTested=$count;formattingValid=$true;stableBindings=$true;legacyPreferences=$true;physicalPrintJobs=0}|ConvertTo-Json
