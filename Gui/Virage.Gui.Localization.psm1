# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only

<#
.SYNOPSIS
Loads the GUI languages and translates controls and messages.

.DESCRIPTION
Start-VirageRIP.ps1 and the GUI modules import this module. It reads the JSON
catalogs in Locales, resolves language preferences and binds translated text
to stable resource IDs when the user changes languages.

.COMPONENT
VirageRIP Localization
#>

Set-StrictMode -Version 2.0
$script:catalog=Get-Content (Join-Path $PSScriptRoot 'Locales/catalog.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$script:messages=Get-Content (Join-Path $PSScriptRoot 'Locales/messages.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$script:languages=@($script:catalog.languages)
$script:language='en-US'
$script:loaded=@{}
$script:aliases=New-Object 'Collections.Generic.Dictionary[string,string]' ([StringComparer]::Ordinal)
$script:prefixes=@()
foreach($message in $script:messages.messages){
    if(-not $script:aliases.ContainsKey($message.source)){$script:aliases[$message.source]=$message.id}
    if(-not $script:aliases.ContainsKey($message.english)){$script:aliases[$message.english]=$message.id}
}
<#
.SYNOPSIS
Returns the supported GUI language choices.

.DESCRIPTION
Reads the language choices used to populate the language selector.

.INPUTS
None.

.OUTPUTS
System.Management.Automation.PSCustomObject. One supported language record per picker entry.
#>
function Get-VirageLanguages {
    foreach($entry in $script:languages){[pscustomobject]@{Value=$entry.code;Label=$entry.name}}
}
<#
.SYNOPSIS
Resolves a requested culture to a supported language identifier.

.DESCRIPTION
Applies the catalog fallback when the requested language cannot be used.

.PARAMETER Language
Requested GUI language ID, such as de-DE.

.INPUTS
None.

.OUTPUTS
System.String. Supported language ID or the English fallback.
#>
function Resolve-VirageLanguage([string]$Language){
    if($Language -eq 'en'){$Language='en-US'}elseif($Language -eq 'ru'){$Language='ru-RU'}
    foreach($entry in $script:languages){if($entry.code -eq $Language){return [string]$entry.code}}
    return 'en-US'
}
<#
.SYNOPSIS
Rebuilds lookup aliases for source phrases and loaded translations.

.DESCRIPTION
Allows already translated labels to be resolved back to their stable resource phrase when
switching languages.

.INPUTS
None.
#>
function Update-VirageAliases {
    $script:prefixes=@($script:aliases.Keys|Where-Object{$_.EndsWith(' ')}|Sort-Object Length -Descending)
}
<#
.SYNOPSIS
Loads the selected language resources and switches the active translation lookup.

.DESCRIPTION
Updates the active language, loads translations as needed, and refreshes the alias lookup.

.PARAMETER Language
Requested GUI language ID, such as de-DE.

.INPUTS
None.

.COMPONENT
VirageRIP Localization
#>
function Set-VirageLanguage([string]$Language){
    $script:language=Resolve-VirageLanguage $Language
    if(-not $script:loaded.ContainsKey($script:language)){
        $data=Get-Content (Join-Path $PSScriptRoot ('Locales/'+$script:language+'.json')) -Raw -Encoding UTF8 | ConvertFrom-Json
        $values=@{}
        foreach($entry in $data.strings.PSObject.Properties){
            $values[$entry.Name]=[string]$entry.Value
            if(-not $script:aliases.ContainsKey([string]$entry.Value)){$script:aliases[[string]$entry.Value]=$entry.Name}
        }
        $script:loaded[$script:language]=$values
        Update-VirageAliases
    }
}
<#
.SYNOPSIS
Returns the language identifier currently used by the GUI.

.DESCRIPTION
Returns the active language ID so callers can persist the setting and format localized
controls.

.INPUTS
None.

.OUTPUTS
System.String. Active language ID.
#>
function Get-VirageLanguage{return $script:language}
<#
.SYNOPSIS
Maps a source phrase to a stable translation binding.

.DESCRIPTION
Prefix bindings retain the dynamic text appended by the caller.

.PARAMETER Text
Source phrase or loaded translation to resolve.

.INPUTS
None.

.OUTPUTS
System.Management.Automation.PSCustomObject. Resource ID and suffix when the phrase can be
bound.
#>
function Get-VirageTextBinding([AllowEmptyString()][string]$Text){
    if([string]::IsNullOrEmpty($Text)){return $null}
    if($script:aliases.ContainsKey($Text)){return [pscustomobject]@{Id=$script:aliases[$Text];Suffix=''}}
    foreach($prefix in $script:prefixes){
        if($Text.StartsWith($prefix,[StringComparison]::Ordinal)){
            return [pscustomobject]@{Id=$script:aliases[$prefix];Suffix=$Text.Substring($prefix.Length)}
        }
    }
    return $null
}
<#
.SYNOPSIS
Renders a previously resolved binding in the active language.

.DESCRIPTION
Applies the current translation to the binding and retains any dynamic suffix.

.PARAMETER Binding
Stable phrase binding returned by Get-VirageTextBinding.

.INPUTS
None.

.OUTPUTS
System.String. Localized text with the original dynamic suffix.
#>
function Get-VirageBoundText($Binding){
    if($null -eq $Binding){return ''}
    return [string]$script:loaded[$script:language][$Binding.Id]+$Binding.Suffix
}
<#
.SYNOPSIS
Translates a phrase with the current resources and preserves unmatched text.

.DESCRIPTION
Provides a direct lookup for text that does not need to retain a binding across language
changes.

.PARAMETER Text
Source phrase to display. Empty and unmatched text can pass through.

.INPUTS
None.

.OUTPUTS
System.String. Localized phrase or the supplied text when it has no binding.
#>
function Get-VirageText([AllowEmptyString()][string]$Text){
    if($null -eq $Text){return ''}
    $binding=Get-VirageTextBinding $Text
    if($null -ne $binding){return Get-VirageBoundText $binding}
    return $Text
}
Set-VirageLanguage 'en-US'
Export-ModuleMember -Function Get-VirageText,Set-VirageLanguage,Get-VirageLanguage,Get-VirageLanguages,Resolve-VirageLanguage,Get-VirageTextBinding,Get-VirageBoundText
