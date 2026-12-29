# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
#requires -Version 5.1

<#
.SYNOPSIS
Generates the C table of printer heads and ink channels for VirageRIP Light.

.DESCRIPTION
CMake runs this script after Curate-Xml.ps1. It reads the generated printer
catalog and the ink-channel abbreviation map, then writes the C source
compiled into the print engine.

.PARAMETER Xml
Directory of the generated XML catalog, such as build\catalog\xml.

.PARAMETER Abbreviations
JSON mapping of ink channel names to abbreviations. Use Core\tools\qtr-abbrev.json.

.PARAMETER COutput
Path of the generated C source file. Use a location under the build directory.

.EXAMPLE
PS C:\Dev\VirageRIP> .\Core\tools\New-HeadTable.ps1 -Xml .\build\catalog\xml -Abbreviations .\Core\tools\qtr-abbrev.json -COutput .\build\catalog\heads.c

Generates the head table from an existing curated catalog.

.PARAMETER Help
Displays usage, parameters and examples.

.PARAMETER HelpOption
Accepts /help, --help and /? as standalone arguments.
#>
[CmdletBinding(DefaultParameterSetName='Help',PositionalBinding=$false)]
param(
    [Parameter(Mandatory=$true,ParameterSetName='Run')][string]$Xml,
    [Parameter(Mandatory=$true,ParameterSetName='Run')][string]$Abbreviations,
    [Parameter(Mandatory=$true,ParameterSetName='Run')][string]$COutput,
    [Parameter(ParameterSetName='Help')][Alias('h','?')][switch]$Help,
    [Parameter(ParameterSetName='Help',Position=0)][ValidateSet('/help','--help','/?')][string]$HelpOption
)
if($PSCmdlet.ParameterSetName -eq 'Help'){
    if($Help -or $HelpOption){
        Get-Help -Name $PSCommandPath -Detailed
    }else{
        Write-Output 'Run .\New-HeadTable.ps1 -Help for parameters and examples. Also accepts -h, -?, /help, --help and /?.'
    }
    return
}
$ErrorActionPreference='Stop'
$encoding=[Text.UTF8Encoding]::new($false)
$namespace='http://gimp-print.sourceforge.net/xsd/gp.xsd-1.0'
$documents=@{}
$abbreviationsData=[IO.File]::ReadAllText($Abbreviations,$encoding) | ConvertFrom-Json

function Read-CatalogXml([string]$Relative) {
    if (!$documents.ContainsKey($Relative)) {
        $settings=[Xml.XmlReaderSettings]::new()
        $settings.DtdProcessing='Prohibit'
        $reader=[Xml.XmlReader]::Create((Join-Path $Xml $Relative),$settings)
        try {
            $document=[Xml.XmlDocument]::new()
            $document.Load($reader)
            $documents[$Relative]=$document
        } finally { $reader.Dispose() }
    }
    return $documents[$Relative]
}
function Find-InkGroup([string]$Model) {
    $relative="escp2/model/model_$Model.xml"
    $visited=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    while ($relative) {
        if (!$visited.Add($relative)) { throw "Cyclic model inheritance: $relative" }
        $node=(Read-CatalogXml $relative).GetElementsByTagName('escp2Model',$namespace).Item(0)
        if (!$node) { throw "Invalid printer model: $relative" }
        $group=$node['inkGroup',$namespace]
        if ($group -and $group.HasAttribute('src')) { return $group.GetAttribute('src') }
        $relative=$node.GetAttribute('base')
    }
    throw "No ink group for model $Model"
}
function Get-ExtendedInkSets([string]$Group) {
    $inkList=(Read-CatalogXml $Group).GetElementsByTagName('InkList',$namespace).Item(0)
    if (!$inkList) { return }
    foreach ($ink in $inkList.ChildNodes) {
        if ($ink -isnot [Xml.XmlElement] -or $ink.LocalName -cne 'InkName' -or $ink.GetAttribute('InkID') -cne 'Extended') { continue }
        $slots=@(foreach ($kind in 'Channels','AuxChannels') {
            $set=$ink[$kind,$namespace]
            if (!$set) { continue }
            foreach ($channel in $set.ChildNodes) {
                if ($channel.LocalName -cne 'channel') { continue }
                foreach ($slot in $channel.ChildNodes) {
                    if ($slot.LocalName -cne 'subchannel') { continue }
                    $name=$slot.GetAttribute('name')
                    $text=$slot.GetAttribute('text')
                    [ordered]@{
                        name=$name; text=$(if($text){$text}else{$name})
                        color=[int]$slot.GetAttribute('color'); subchannel=[int]$slot.GetAttribute('subchannel')
                        aux=($kind -ceq 'AuxChannels')
                    }
                }
            }
        })
        [pscustomobject]@{Name=$ink.GetAttribute('name');Slots=$slots}
    }
}
function Escape-C([string]$Text) {
    return $Text.Replace('\','\\').Replace('"','\"').Replace("`n",'\n').Replace("`r",'\r')
}

$heads=[Collections.Generic.List[object]]::new()
$drivers=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
foreach ($printer in (Read-CatalogXml 'printers/escp2.xml').GetElementsByTagName('printer',$namespace)) {
    $driver=$printer.GetAttribute('driver')
    $model=$printer.GetAttribute('model')
    $group=Find-InkGroup $model
    $abbrevs=[Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
    foreach ($entry in $abbreviationsData.default.PSObject.Properties) { $abbrevs[$entry.Name]=$entry.Value }
    $overrides=$abbreviationsData.PSObject.Properties[[IO.Path]::GetFileName($group)]
    if ($overrides) {
        foreach ($entry in $overrides.Value.PSObject.Properties) { $abbrevs[$entry.Name]=$entry.Value }
    }
    foreach ($inkSet in Get-ExtendedInkSets $group) {
        $codes=[Collections.Generic.List[string]]::new()
        foreach ($slot in $inkSet.Slots) {
            if (!$abbrevs.ContainsKey($slot.name)) { throw "Missing abbreviation for $driver / $($slot.name)" }
            $code=$abbrevs[$slot.name]
            if ($codes.Contains($code)) { throw "Duplicate abbreviation $code for $driver / $($inkSet.Name)" }
            $slot.code=$code
            $codes.Add($code)
        }
        $heads.Add([ordered]@{
            driver=$driver; model=[int]$model; printer=$printer.GetAttribute('name')
            inkgroup=$group; inkset=$inkSet.Name
            channels=$inkSet.Slots.Count; codes=($codes -join ','); slots=$inkSet.Slots
        })
        [void]$drivers.Add($driver)
    }
}

$c=[Collections.Generic.List[string]]::new()
$c.Add('/* Generated by tools/New-HeadTable.ps1 from the curated XML data. DO NOT EDIT. */')
$c.Add('#include <tirage/tirage-heads.h>')
$c.Add('')
$c.Add('static const tirage_slot_t tirage_slots[] = {')
$offsets=[Collections.Generic.List[int]]::new()
$offset=0
foreach ($head in $heads) {
    $offsets.Add($offset)
    foreach ($slot in $head.slots) {
        $c.Add(('  {{ "{0}", "{1}", "{2}", {3}, {4}, {5} }},' -f
            (Escape-C $slot.name),(Escape-C $slot.text),(Escape-C $slot.code),$slot.color,$slot.subchannel,[int]$slot.aux))
        $offset++
    }
}
$c.Add('};')
$c.Add('')
$c.Add('const tirage_head_t tirage_heads[] = {')
for ($i=0;$i -lt $heads.Count;$i++) {
    $head=$heads[$i]
    $c.Add(('  {{ "{0}", {1}, "{2}", "{3}", "{4}", {5}, "{6}", &tirage_slots[{7}], 1 }},' -f
        (Escape-C $head.driver),$head.model,(Escape-C $head.printer),(Escape-C $head.inkgroup),(Escape-C $head.inkset),
        $head.channels,(Escape-C $head.codes),$offsets[$i]))
}
$c.Add('};')
$c.Add('')
$c.Add("const int tirage_head_count = $($heads.Count);")
[IO.File]::WriteAllText($COutput,(($c -join "`n")+"`n"),$encoding)
Write-Host "Generated $($heads.Count) head definitions for $($drivers.Count) drivers."
