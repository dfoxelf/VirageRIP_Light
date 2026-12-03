# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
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
function Get-VirageLanguages {
    foreach($entry in $script:languages){[pscustomobject]@{Value=$entry.code;Label=$entry.name}}
}
function Resolve-VirageLanguage([string]$Language){
    if($Language -eq 'en'){$Language='en-US'}elseif($Language -eq 'ru'){$Language='ru-RU'}
    foreach($entry in $script:languages){if($entry.code -eq $Language){return [string]$entry.code}}
    return 'en-US'
}
function Update-VirageAliases {
    $script:prefixes=@($script:aliases.Keys|Where-Object{$_.EndsWith(' ')}|Sort-Object Length -Descending)
}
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
function Get-VirageLanguage{return $script:language}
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
function Get-VirageBoundText($Binding){
    if($null -eq $Binding){return ''}
    return [string]$script:loaded[$script:language][$Binding.Id]+$Binding.Suffix
}
function Get-VirageText([AllowEmptyString()][string]$Text){
    if($null -eq $Text){return ''}
    $binding=Get-VirageTextBinding $Text
    if($null -ne $binding){return Get-VirageBoundText $binding}
    return $Text
}
Set-VirageLanguage 'en-US'
Export-ModuleMember -Function Get-VirageText,Set-VirageLanguage,Get-VirageLanguage,Get-VirageLanguages,Resolve-VirageLanguage,Get-VirageTextBinding,Get-VirageBoundText
