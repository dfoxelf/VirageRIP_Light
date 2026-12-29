# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
#requires -Version 5.1

<#
.SYNOPSIS
Builds the XML catalog used by VirageRIP Light.

.DESCRIPTION
CMake runs this script at configure time. It selects the printers listed in
Printers, copies their XML dependencies and applies the optional overlay.
The script writes a list of generated XML paths and a catalog report. It removes obsolete
generated entries from Output when they are listed in the previous manifest.
Use a dedicated build directory for Output, Manifest and Report.

.PARAMETER Source
Directory containing the base XML catalog, usually Core\src\xml.

.PARAMETER Printers
Text file listing the printer IDs to include, usually Core\data\printers.txt.

.PARAMETER Output
Directory in which to create the generated XML tree.

.PARAMETER Manifest
Path of the generated XML file list. The previous manifest identifies
generated XML files that can be removed when they are no longer needed.

.PARAMETER Report
Path of the generated text report with the printer and XML inventory.

.PARAMETER Overlay
Optional project XML directory. Files there take precedence over base XML
at matching paths. VirageRIP Light uses Core\src\xml-tirage.

.PARAMETER NoCustomInkList
Omits automatic addition of the custom ink list to ink XML.

.EXAMPLE
PS C:\Dev\VirageRIP> .\Core\tools\Curate-Xml.ps1 -Source .\Core\src\xml -Printers .\Core\data\printers.txt -Overlay .\Core\src\xml-tirage -Output .\build\catalog\xml -Manifest .\build\catalog\xml-manifest.txt -Report .\build\catalog\xml-report.txt

Generates the same catalog as the Windows build in a separate build directory.

.PARAMETER Help
Displays usage, parameters and examples.

.PARAMETER HelpOption
Accepts /help, --help and /? as standalone arguments.
#>
[CmdletBinding(DefaultParameterSetName='Help',PositionalBinding=$false)]
param(
    [Parameter(Mandatory=$true,ParameterSetName='Run')][string]$Source,
    [Parameter(Mandatory=$true,ParameterSetName='Run')][string]$Printers,
    [Parameter(Mandatory=$true,ParameterSetName='Run')][string]$Output,
    [Parameter(Mandatory=$true,ParameterSetName='Run')][string]$Manifest,
    [Parameter(Mandatory=$true,ParameterSetName='Run')][string]$Report,
    [Parameter(ParameterSetName='Run')][string]$Overlay,
    [Parameter(ParameterSetName='Run')][switch]$NoCustomInkList,
    [Parameter(ParameterSetName='Help')][Alias('h','?')][switch]$Help,
    [Parameter(ParameterSetName='Help',Position=0)][ValidateSet('/help','--help','/?')][string]$HelpOption
)
if($PSCmdlet.ParameterSetName -eq 'Help'){
    if($Help -or $HelpOption){
        Get-Help -Name $PSCommandPath -Detailed
    }else{
        Write-Output 'Run .\Curate-Xml.ps1 -Help for parameters and examples. Also accepts -h, -?, /help, --help and /?.'
    }
    return
}
$ErrorActionPreference='Stop'
$encoding=[Text.UTF8Encoding]::new($false)
$namespace='http://gimp-print.sourceforge.net/xsd/gp.xsd-1.0'
$outputRoot=[IO.Path]::GetFullPath($Output).TrimEnd([IO.Path]::DirectorySeparatorChar)+[IO.Path]::DirectorySeparatorChar

function Read-Text([string]$Path) {
    [IO.File]::ReadAllText($Path,$encoding).Replace("`r`n","`n").Replace("`r","`n")
}
function Read-Xml([string]$Path) {
    $settings=[Xml.XmlReaderSettings]::new()
    $settings.DtdProcessing='Prohibit'
    $reader=[Xml.XmlReader]::Create($Path,$settings)
    try {
        $document=[Xml.XmlDocument]::new()
        $document.Load($reader)
        return $document
    } finally { $reader.Dispose() }
}
function Find-Source([string]$Relative) {
    if ($Overlay) {
        $candidate=Join-Path $Overlay $Relative
        if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $candidate }
    }
    $candidate=Join-Path $Source $Relative
    if (-not (Test-Path -LiteralPath $candidate -PathType Leaf)) { throw "Missing XML file: $Relative" }
    return $candidate
}
function Add-CustomInkList([string]$Text) {
    if (!$Text.Contains('InkID="Extended"') -or $Text.Contains('name="custom"')) { return $Text }
    $first=[regex]::Match($Text,'(?s)<InkList\b.*?</InkList>').Value
    $shades=[regex]::Match($first,'(?s)[ \t]*<Shades>.*?</Shades>[ \t]*\n').Value
    $inks=@([regex]::Matches($first,'(?s)[ \t]*<InkName\b[^>]*>.*?</InkName>[ \t]*\n') |
        ForEach-Object Value)
    if (-not (($inks -join '').Contains('InkID="Extended"'))) { throw 'Extended inkset is missing from the first InkList.' }
    $block=@'

<!-- TirageRIP: custom ink sets. No initSequence, so no OEM black-switch
     (IK) or ink-set remote command is emitted; the printer keeps its
     current black selection. Raw N-channel printing uses these inksets. -->
<InkList translate="text" name="custom" text="Custom ink set (no black switch)">
'@
    $end=$Text.LastIndexOf('</escp2InkGroup>',[StringComparison]::Ordinal)
    if ($end -lt 0) { throw 'Missing escp2InkGroup closing tag.' }
    return $Text.Insert($end,($block.Replace("`r`n","`n")+"`n"+$shades+($inks -join '')+"</InkList>`n"))
}
function Add-MediaFeatures([string]$Text) {
    $marker='<feature name="PlatenGap"/>'
    $index=$Text.IndexOf($marker,[StringComparison]::Ordinal)
    if ($index -ge 0) {
        $missing=foreach ($name in 'ScanDryTime','PaperThickness') {
            if (!$Text.Contains(('name="{0}"' -f $name))) { "`n<feature name=`"$name`"/>" }
        }
        $Text=$Text.Insert($index+$marker.Length,($missing -join ''))
    }
    if (!$NoCustomInkList -and $Text.Contains('<ink ') -and !$Text.Contains('name="custom"')) {
        $Text=[regex]::Replace($Text,'(?s)(<paper\b[^>]*>)(.*?)(</paper>)',[Text.RegularExpressions.MatchEvaluator]{
            param($paper)
            $body=$paper.Groups[2].Value
            $ink=[regex]::Match($body,'(?s)([ \t]*)<ink\b([^>]*)>(.*?)</ink>[ \t]*\n')
            if (!$ink.Success) { return $paper.Value }
            $attributes=[regex]::new('name="[^"]*"').Replace($ink.Groups[2].Value,'name="custom"',1)
            $attributes=[regex]::new('text="[^"]*"').Replace($attributes,'text="Custom ink set"',1)
            if (!$body.EndsWith("`n")) { $body+="`n" }
            return $paper.Groups[1].Value+$body+$ink.Groups[1].Value+'<ink'+$attributes+'>'+
                $ink.Groups[3].Value+"</ink>`n"+$paper.Groups[3].Value
        })
    }
    return $Text
}

$drivers=@([IO.File]::ReadAllLines($Printers,$encoding) |
    ForEach-Object { ($_ -split '#',2)[0].Trim() } | Where-Object { $_ })
if (!$drivers.Count -or ($drivers | Sort-Object -Unique).Count -ne $drivers.Count) { throw 'Empty or duplicate printer IDs.' }
$text=Read-Text (Join-Path $Source 'printers/escp2.xml')
$pattern='(?s)[ \t]*<printer\b[^>]*?(?:/>|>.*?</printer>)[ \t]*\n'
$entries=[regex]::Matches($text,$pattern)
if (!$entries.Count) { throw 'No printer definitions found.' }
$head=$text.Substring(0,$entries[0].Index)
$last=$entries[$entries.Count-1]
$tail=$text.Substring($last.Index+$last.Length)
$fragments=@($entries)
if ($Overlay -and (Test-Path -LiteralPath (Join-Path $Overlay 'printers') -PathType Container)) {
    $files=@(Get-ChildItem -LiteralPath (Join-Path $Overlay 'printers') -Filter '*.xml' -File | Sort-Object Name)
    foreach ($file in $files) { $fragments+=@([regex]::Matches((Read-Text $file.FullName),$pattern)) }
}
$body=foreach ($entry in $fragments) {
    $driver=[regex]::Match($entry.Value,'driver="([^"]+)"').Groups[1].Value
    if ($driver -cin $drivers) { $entry.Value }
}
$catalog=$head+($body -join '')+$tail
$printerPath=Join-Path $outputRoot 'printers/escp2.xml'
[void][IO.Directory]::CreateDirectory((Split-Path $printerPath -Parent))
[IO.File]::WriteAllText($printerPath,$catalog,$encoding)
$models=@{}
$names=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
foreach ($node in (Read-Xml $printerPath).GetElementsByTagName('printer',$namespace)) {
    $driver=$node.GetAttribute('driver')
    if ($models.ContainsKey($driver) -or !$names.Add($node.GetAttribute('name'))) { throw "Duplicate printer: $driver" }
    $models[$driver]=$node.GetAttribute('model')
}
foreach ($driver in $drivers) { if (!$models.ContainsKey($driver)) { throw "Unknown printer: $driver" } }

$written=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
foreach ($relative in 'printers/escp2.xml','escp2/inks/defaultblack.xml','papers/standard.xml','dither/matrix-1x1.xml','dither/matrix-2x1.xml','dither/matrix-4x1.xml') {
    [void]$written.Add($relative)
}
$chains=@{}
$modelInks=@{}
$references=@('media','inputSlots','mediaSizes','printerWeaves','qualityPresets','resolutions','inkGroup')
foreach ($model in ($models.Values | Sort-Object -Unique)) {
    $chain=[Collections.Generic.List[string]]::new()
    $relative="escp2/model/model_$model.xml"
    while ($relative) {
        if ($chain.Contains($relative)) { throw "Cyclic model inheritance: $relative" }
        $chain.Add($relative)
        [void]$written.Add($relative)
        $node=(Read-Xml (Find-Source $relative)).GetElementsByTagName('escp2Model',$namespace).Item(0)
        if (!$node) { throw "Invalid printer model: $relative" }
        foreach ($child in $node.ChildNodes) {
            if ($child.LocalName -cnotin $references -or $child -isnot [Xml.XmlElement]) { continue }
            $related=$child.GetAttribute('src')
            if (!$related) { continue }
            [void]$written.Add($related)
            if ($child.LocalName -ceq 'inkGroup' -and !$modelInks.ContainsKey($model)) { $modelInks[$model]=$related }
        }
        $relative=$node.GetAttribute('base')
    }
    $chains[$model]=$chain
}

[string[]]$paths=@($written)
[Array]::Sort($paths,[StringComparer]::Ordinal)
foreach ($relative in $paths) {
    if ($relative -eq 'printers/escp2.xml') { continue }
    $item=Find-Source $relative
    $destination=Join-Path $outputRoot $relative
    [void][IO.Directory]::CreateDirectory((Split-Path $destination -Parent))
    if ($relative.StartsWith('escp2/inks/') -or $relative.StartsWith('escp2/media/')) {
        $original=Read-Text $item
        $updated=$original
        if ($relative -ceq 'escp2/inks/pro_ultrachrome_k3v4.xml') {
            $updated=[regex]::new('(?s)(</InkList>)(\n\n <InkName[^>]*name="PhysicalCMYK"[^>]*>.*?</InkName>)').Replace($updated,('$2'+"`n"+'$1'),1)
        }
        if ($relative.StartsWith('escp2/media/')) { $updated=Add-MediaFeatures $updated }
        elseif (!$NoCustomInkList) { $updated=Add-CustomInkList $updated }
        if ($updated -cne $original) {
            [IO.File]::WriteAllText($destination,$updated,$encoding)
            [void](Read-Xml $destination)
            continue
        }
    }
    [IO.File]::Copy($item,$destination,$true)
}

if (Test-Path -LiteralPath $Manifest -PathType Leaf) {
    foreach ($line in [IO.File]::ReadAllLines($Manifest,$encoding)) {
        # Read both the current path list and manifests left by older builds.
        if ($line -match '^([\w./-]+\.xml)$' -or $line -match '^[a-f0-9]{64}  ([\w./-]+\.xml)  \d+$') {
            $relative=$Matches[1]
        } else { continue }
        if ($written.Contains($relative)) { continue }
        $stale=[IO.Path]::GetFullPath((Join-Path $outputRoot $relative))
        if ($stale.StartsWith($outputRoot,[StringComparison]::Ordinal) -and (Test-Path -LiteralPath $stale -PathType Leaf)) {
            Remove-Item -LiteralPath $stale
        }
    }
}
[IO.File]::WriteAllText($Manifest,(($paths -join "`n")+"`n"),$encoding)
$rows=foreach ($driver in $drivers) {
    $model=$models[$driver];$ink=$modelInks[$model]
    $sets=@()
    if ($ink) {
        $first=(Read-Xml (Join-Path $outputRoot $ink)).GetElementsByTagName('InkList',$namespace).Item(0)
        $sets=@(foreach ($node in $first.ChildNodes) {
            if ($node -is [Xml.XmlElement] -and $node.LocalName -ceq 'InkName' -and $node.GetAttribute('InkID') -ceq 'Extended') {
                '{0}:{1}' -f $node.GetAttribute('name'),$node.GetElementsByTagName('subchannel',$namespace).Count
            }
        })
    }
    $chain=@($chains[$model] | ForEach-Object { [IO.Path]::GetFileName($_) }) -join ' > '
    '{0}  {1}  {2}  {3}  {4}' -f $driver,$model,$chain, $(if($ink){$ink}else{'-'}), $(if($sets.Count){$sets -join ' '}else{'NONE'})
}
$heading='# driver  model  base-chain  ink-file  extended-inksets(name:channels)'
[IO.File]::WriteAllText($Report,((@($heading)+$rows -join "`n")+"`n"),$encoding)
Write-Host "Curated $($drivers.Count) printers, $($paths.Count) XML files."
