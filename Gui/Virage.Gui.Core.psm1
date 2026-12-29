# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
# Windows PowerShell 5.1. No printer is opened by capability discovery.

<#
.SYNOPSIS
Builds native RIP commands and queries the printer catalog for the GUI.

.DESCRIPTION
Start-VirageRIP.ps1 imports this module for XML catalog access, native process
launching, printer capabilities and argument construction for print and preview
jobs. Capability discovery does not open a printer.

.COMPONENT
VirageRIP Native Runtime
#>

Set-StrictMode -Version 2.0
$script:prnProfileChannelCache=$null
Import-Module (Join-Path $PSScriptRoot 'Virage.Gui.Localization.psm1')

<#
.SYNOPSIS
Quotes one argument for the Windows native process command line.

.DESCRIPTION
Escapes backslashes around embedded and closing quotes so paths and literal quotes survive parsing.

.PARAMETER Value
One raw argument, including an empty string. Do not prequote it.

.INPUTS
None.

.OUTPUTS
System.String. One Windows command-line argument including its enclosing quotes.
#>
function ConvertTo-VirageNativeArgument {
    param([AllowEmptyString()][string]$Value)
    if ($Value.IndexOf([char]0) -ge 0) { throw (Get-VirageText 'Аргумент содержит нулевой символ.') }
    $builder = New-Object System.Text.StringBuilder
    [void]$builder.Append([char]34); $slashes = 0
    foreach ($ch in $Value.ToCharArray()) {
        if ($ch -eq [char]92) { $slashes++; continue }
        if ($ch -eq [char]34) { [void]$builder.Append(('\' * (2 * $slashes + 1))) }
        else { [void]$builder.Append(('\' * $slashes)) }
        [void]$builder.Append($ch); $slashes = 0
    }
    [void]$builder.Append(('\' * (2 * $slashes)))
    [void]$builder.Append([char]34)
    $builder.ToString()
}
<#
.SYNOPSIS
Starts a native VirageRIP process with redirected UTF-8 output.

.DESCRIPTION
Sets the XML catalog path and optionally writes bytes to standard input. The caller owns the returned running process.

.PARAMETER Executable
Path to the native program.

.PARAMETER Arguments
Individual argument values before Windows command-line quoting.

.PARAMETER RuntimeDirectory
Working directory containing the bundled XML catalog.

.PARAMETER InputBytes
Optional binary data written to standard input before returning.

.INPUTS
None.

.OUTPUTS
System.Diagnostics.Process. The running process. The caller must dispose it.
#>
function New-VirageProcess {
    param([string]$Executable, [string[]]$Arguments, [string]$RuntimeDirectory, [byte[]]$InputBytes=$null)
    $info = New-Object System.Diagnostics.ProcessStartInfo
    $info.FileName = $Executable
    $info.Arguments = (($Arguments | ForEach-Object { ConvertTo-VirageNativeArgument $_ }) -join ' ')
    $info.WorkingDirectory = $RuntimeDirectory
    $info.UseShellExecute = $false; $info.CreateNoWindow = $true
    $info.WindowStyle = [System.Diagnostics.ProcessWindowStyle]::Hidden
    $info.RedirectStandardOutput = $true; $info.RedirectStandardError = $true
    $info.RedirectStandardInput = $null -ne $InputBytes
    $info.StandardOutputEncoding = New-Object System.Text.UTF8Encoding($false)
    $info.StandardErrorEncoding = New-Object System.Text.UTF8Encoding($false)
    $info.EnvironmentVariables['STP_DATA_PATH'] = Join-Path $RuntimeDirectory 'xml'
    $process = New-Object System.Diagnostics.Process
    $process.StartInfo = $info
    if (-not $process.Start()) { $process.Dispose(); throw (Get-VirageText 'Не удалось запустить RIP.') }
    if($null -ne $InputBytes){
        try{$process.StandardInput.BaseStream.Write($InputBytes,0,$InputBytes.Length);$process.StandardInput.Close()}
        catch{try{$process.Kill()}catch{};$process.Dispose();throw}
    }
    return $process
}
<#
.SYNOPSIS
Runs a short native query and returns its standard output and error text.

.DESCRIPTION
Reads both redirected streams asynchronously and throws on timeout or on an exit code outside the allowed set.

.PARAMETER RuntimeDirectory
Directory containing the tool and its XML catalog.

.PARAMETER Tool
Executable file name within the runtime directory.

.PARAMETER Arguments
Individual arguments for the native query.

.PARAMETER AllowedExitCodes
Exit codes treated as successful. The default allows only zero.

.INPUTS
None.

.OUTPUTS
System.Management.Automation.PSCustomObject. Output and Error hold the two captured streams.
#>
function Invoke-VirageQuery {
    param([string]$RuntimeDirectory, [string]$Tool, [string[]]$Arguments, [int[]]$AllowedExitCodes=@(0))
    $process = New-VirageProcess (Join-Path $RuntimeDirectory $Tool) $Arguments $RuntimeDirectory
    try {
        $out = $process.StandardOutput.ReadToEndAsync(); $err = $process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit(15000)) { $process.Kill(); $process.WaitForExit(); throw (Get-VirageText 'Истекло время получения параметров RIP.') }
        $stdout = $out.GetAwaiter().GetResult(); $stderr = $err.GetAwaiter().GetResult()
        if ($AllowedExitCodes -notcontains $process.ExitCode) { throw ($stderr.Trim() + (Get-VirageText ' (код ') + $process.ExitCode + ')') }
        return [pscustomobject]@{ Output = $stdout; Error = $stderr }
    } finally { $process.Dispose() }
}
<#
.SYNOPSIS
Loads a catalog XML file without resolving external XML resources.

.DESCRIPTION
Loads the document through an XML reader configured for local, DTD-free runtime data.

.PARAMETER Path
Path to the XML file.

.INPUTS
None.

.OUTPUTS
System.Xml.XmlDocument. The parsed runtime document.
#>
function Read-VirageXml {
    param([string]$Path)
    $document = New-Object System.Xml.XmlDocument
    $document.XmlResolver = $null
    $settings = New-Object System.Xml.XmlReaderSettings
    $settings.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit; $settings.XmlResolver = $null
    $reader = [System.Xml.XmlReader]::Create($Path, $settings)
    try { $document.Load($reader) } finally { $reader.Dispose() }
    return ,$document
}
<#
.SYNOPSIS
Reads the supported printer drivers and their labels from the runtime catalog.

.DESCRIPTION
Uses the ESC/P2 printer registry so the picker can store driver IDs separately from display
names.

.PARAMETER RuntimeDirectory
Directory containing the VirageRIP executable and its supporting runtime data.

.INPUTS
None.

.OUTPUTS
System.Management.Automation.PSCustomObject. One Value and Label record per printer.
#>
function Get-VirageCatalog {
    param([string]$RuntimeDirectory)
    $document = Read-VirageXml (Join-Path $RuntimeDirectory 'xml/printers/escp2.xml')
    @($document.SelectNodes('//*[local-name()="printer"]') | ForEach-Object {
        $driver=$_.GetAttribute('driver')
        $label=if($driver -eq 'escp2-artisan1430'){'Epson Stylus Photo 1500W / Artisan 1430'}else{$_.GetAttribute('name')}
        [pscustomobject]@{Value=$driver;Label=$label}
    } | Sort-Object Label)
}
<#
.SYNOPSIS
Builds a lookup of paper IDs, labels, and dimensions from the runtime catalog.

.DESCRIPTION
Indexes standard paper definitions by stable paper ID. Width and height are measured in points.

.PARAMETER RuntimeDirectory
Directory containing the VirageRIP executable and its supporting runtime data.

.INPUTS
None.

.OUTPUTS
System.Collections.Hashtable. Paper entries indexed by ID.
#>
function Get-ViragePaperCatalog {
    param([string]$RuntimeDirectory)
    $document = Read-VirageXml (Join-Path $RuntimeDirectory 'xml/papers/standard.xml')
    $papers = @{}
    foreach ($node in $document.SelectNodes('//*[local-name()="paper"]')) {
        $description = $node.SelectSingleNode('*[local-name()="description"]')
        $width = $node.SelectSingleNode('*[local-name()="width"]')
        $height = $node.SelectSingleNode('*[local-name()="height"]')
        if (-not $width -or -not $height) { continue }
        $id = $node.GetAttribute('name')
        $papers[$id] = [pscustomobject]@{
            Value = $id; Label = $(if ($description) { $description.GetAttribute('value') } else { $id })
            Width = [double]::Parse($width.GetAttribute('value'), [cultureinfo]::InvariantCulture)
            Height = [double]::Parse($height.GetAttribute('value'), [cultureinfo]::InvariantCulture)
        }
    }
    return $papers
}
<#
.SYNOPSIS
Loads the requested ESC/P2 data section through the model XML and its inheritance chain.

.DESCRIPTION
Walks the model's base chain until it finds the requested section. Rejects cycles and paths
outside the catalog.

.PARAMETER RuntimeDirectory
Directory containing the VirageRIP executable and its supporting runtime data.

.PARAMETER Driver
Stable printer driver ID from the runtime catalog.

.PARAMETER Section
Model XML element referencing the data file, such as inputSlots.

.INPUTS
None.

.OUTPUTS
System.Xml.XmlDocument. The document referenced by the requested model section.
#>
function Get-VirageModelDataXml {
    param([string]$RuntimeDirectory,[string]$Driver,[string]$Section)
    $root=[IO.Path]::GetFullPath((Join-Path $RuntimeDirectory 'xml')).TrimEnd('\')+'\'
    $catalog=Read-VirageXml (Join-Path $root 'printers/escp2.xml')
    $printer=$catalog.SelectNodes('//*[local-name()="printer"]') | Where-Object {$_.GetAttribute('driver') -ceq $Driver} | Select-Object -First 1
    if(-not $printer -or $printer.GetAttribute('model') -notmatch '^\d+$'){throw 'Missing XML printer model'}
    $path=Join-Path $root ('escp2/model/model_'+$printer.GetAttribute('model')+'.xml')
    $visited=@{}
    while($path){
        $path=[IO.Path]::GetFullPath($path)
        if(-not $path.StartsWith($root,[StringComparison]::OrdinalIgnoreCase) -or $visited.ContainsKey($path)){throw 'Invalid XML model inheritance'}
        $visited[$path]=$true
        $document=Read-VirageXml $path
        $model=$document.SelectSingleNode('//*[local-name()="escp2Model"]')
        if(-not $model){throw 'Missing XML model definition'}
        $reference=$model.SelectSingleNode(('*[local-name()="{0}"]' -f $Section))
        if($reference){
            $dataPath=[IO.Path]::GetFullPath((Join-Path $root $reference.GetAttribute('src')))
            if(-not $dataPath.StartsWith($root,[StringComparison]::OrdinalIgnoreCase)){throw 'Invalid model data XML path'}
            return ,(Read-VirageXml $dataPath)
        }
        $base=$model.GetAttribute('base')
        $path=if($base){Join-Path $root $base}else{$null}
    }
    throw "Missing $Section XML for $Driver"
}

<#
.SYNOPSIS
Reads the model's feed definitions for resolving paper and input-slot choices.

.DESCRIPTION
Uses the model's resolved inputSlots section to obtain driver-specific feed labels.

.PARAMETER RuntimeDirectory
Directory containing the VirageRIP executable and its supporting runtime data.

.PARAMETER Driver
Stable printer driver ID from the runtime catalog.

.INPUTS
None.

.OUTPUTS
System.Collections.Hashtable. Input-slot labels indexed by their IDs.
#>
function Get-VirageFeedCatalog {
    param([string]$RuntimeDirectory,[string]$Driver)
    $slots=Get-VirageModelDataXml $RuntimeDirectory $Driver 'inputSlots'
    $labels=@{}
    foreach($node in $slots.SelectNodes('//*[local-name()="slot"]')){
        $id=$node.GetAttribute('name');$text=$node.GetAttribute('text')
        if(Test-ViragePhysicalSource $id){$labels[$id]=if($text){$text}else{$id}}
    }
    return $labels
}

<#
.SYNOPSIS
Reads additional print choices and defaults for the selected driver and black ink.

.DESCRIPTION
Reads model-specific options alongside the engine's advertised options and numeric ranges.

.PARAMETER RuntimeDirectory
Directory containing the VirageRIP executable and its supporting runtime data.

.PARAMETER Driver
Stable printer driver ID from the runtime catalog.

.PARAMETER Ranges
Numeric option ranges already reported by the runtime.

.PARAMETER Options
Choice IDs already reported by the runtime.

.INPUTS
None.

.OUTPUTS
System.Collections.Hashtable. Advanced choice specifications for the model.
#>
function Get-VirageAdvancedPrintChoices {
    param([string]$RuntimeDirectory,[string]$Driver,[hashtable]$Ranges,[hashtable]$Options)
    $result=@{}
    # These desktop models inherit generic mechanical ranges from Claria media.
    # Keep RIP processing controls such as weave and band enhancement available.
    if($Driver -match '^escp2-(?:xp[0-9]+|p50)$'){
        $Ranges=$Ranges.Clone()
        foreach($setting in @($Ranges.Keys)){
            if($setting -ne 'BandEnhancement'){$Ranges.Remove($setting)}
        }
    }
    $media=$null
    if($Ranges.ContainsKey('VacuumIntensity') -or $Ranges.ContainsKey('FeedAdjustment')){
        $media=Get-VirageModelDataXml $RuntimeDirectory $Driver 'media'
    }
    foreach($name in $Ranges.Keys){
        $lower=$Ranges[$name][0];$upper=$Ranges[$name][1]
        $values=switch($name){
            'PageDryTime' {
                for($i=[int]$lower;$i -le $upper;$i++){[pscustomobject]@{Value=[string]$i;Label="$i s"}}
            }
            {$_ -in @('ScanDryTime','ScanMinDryTime')} {
                # The 38xx and 7900/9900 Windows drivers expose 0–5 seconds per pass.
                $maximum=if($Driver -in @('escp2-3800','escp2-3880','escp2-3885','escp2-7900','escp2-9900')){[math]::Min(5,$upper)}else{$upper}
                for($i=[int]($lower*10);$i -le $maximum*10;$i++){
                    $seconds=$i/10
                    [pscustomobject]@{Value=(ConvertTo-VirageNumber $seconds);Label=($seconds.ToString('0.0')+' s')}
                }
            }
            'PaperThickness' {
                for($i=[math]::Max(1,$lower);$i -le [math]::Min(15,$upper);$i++){
                    [pscustomobject]@{Value=[string]$i;Label=(($i/10).ToString('0.0')+' mm')}
                }
            }
            'PlatenGap' {
                # The desktop 38xx uses a different US 01 selector map.
                $choices=if($Driver -in @('escp2-3800','escp2-3880','escp2-3885')){
                    [ordered]@{'1'='Wider';'2'='Wide';'3'='Standard';'4'='Narrow'}
                }elseif($Driver -in @('escp2-p600','escp2-p700','escp2-p800','escp2-p900')){
                    [ordered]@{'1'='Wide'}
                }else{[ordered]@{'0'='Standard';'1'='Wide';'2'='Wider'}}
                foreach($value in $choices.Keys){
                    if([int]$value -ge $lower -and [int]$value -le $upper){
                        [pscustomobject]@{Value=$value;Label=$choices[$value]}
                    }
                }
            }
            {$_ -in @('VacuumIntensity','FeedAdjustment')} {
                if($name -eq 'VacuumIntensity' -and $Driver -in @('escp2-7900','escp2-9900')){
                    $levels=[ordered]@{'51'='Standard';'26'='−1';'16'='−2';'6'='−3';'4'='−4'}
                    foreach($value in $levels.Keys){
                        if([int]$value -ge $lower -and [int]$value -le $upper){
                            [pscustomobject]@{Value=$value;Label=$levels[$value]}
                        }
                    }
                }else{
                    # Firmware encodings vary. Name each available value for a media
                    # preset that actually sets it in the selected model's XML.
                    $selector='//*[local-name()="parameter" and @name="{0}"]' -f $name
                    $presets=@{}
                    if($media){
                        foreach($node in $media.SelectNodes($selector)){
                            $code=0
                            if(-not [int]::TryParse($node.InnerText,[ref]$code) -or
                                $code -lt $lower -or $code -gt $upper -or $presets.ContainsKey($code)){continue}
                            $paper=$node.SelectSingleNode('ancestor::*[local-name()="paper"][1]')
                            if($paper){
                                $label=$paper.GetAttribute('text')
                                if(-not $label){$label=$paper.GetAttribute('name')}
                                if($label){$presets[$code]=$label}
                            }
                        }
                    }
                    foreach($code in ($presets.Keys | Sort-Object)){
                        $label='Media preset: '+$presets[$code]
                        if($name -eq 'FeedAdjustment'){
                            # The engine uses hundredths of a percent for paper feed correction.
                            $label+=' ({0:+0.00;-0.00;0.00}%)' -f ($code/100)
                        }
                        [pscustomobject]@{Value=[string]$code;Label=$label}
                    }
                }
            }
            'BandEnhancement' {
                for($i=[math]::Max(1,$lower);$i -le [math]::Min(2,$upper);$i++){
                    [pscustomobject]@{Value=[string]$i;Label=(([math]::Pow(2,$i)).ToString()+'×')}
                }
            }
        }
        if(@($values).Count -and $null -ne $values){$result[$name]=@($values)}
    }
    if($Options.ContainsKey('Weave') -and $Options['Weave'].Count){
        $labels=@{
            Alternate='Alternate Fill';Ascending='Ascending Fill';Descending='Descending Fill'
            Ascending2X='Ascending Double';Staggered='Nearest Neighbor Avoidance'
        }
        if($Options['Weave'] | Where-Object {-not $labels.ContainsKey($_)}){
            $weaves=Get-VirageModelDataXml $RuntimeDirectory $Driver 'printerWeaves'
            foreach($weave in $weaves.SelectNodes('//*[local-name()="weave" and @name and @text]')){
                $labels[$weave.GetAttribute('name')]=$weave.GetAttribute('text')
            }
        }
        $result['Weave']=@($Options['Weave'] | ForEach-Object {
            $label=if($labels.ContainsKey($_)){$labels[$_]}else{$_}
            [pscustomobject]@{Value=$_;Label=$label}
        })
    }
    return $result
}

<#
.SYNOPSIS
Checks whether a feed represents a physical source offered by the GUI.

.DESCRIPTION
Screens source names before offering them as physical slots or accepting them for a job.

.PARAMETER Name
Driver input-slot ID to check.

.INPUTS
None.

.OUTPUTS
System.Boolean. Whether the supplied feed ID passes the physical-source filter.
#>
function Test-ViragePhysicalSource {
    param([string]$Name)
    return ($Name -and $Name -ne 'None' -and $Name -notmatch '^(?i:auto(?:matic)?(?:[ ._-].*)?)$')
}
$script:featureCache=@{}
<#
.SYNOPSIS
Reads which raster input depths the native runtime can accept.

.DESCRIPTION
Inspects native help to determine whether the GUI can expose raster depth selection.

.PARAMETER RuntimeDirectory
Directory containing the VirageRIP executable and its supporting runtime data.

.INPUTS
None.

.OUTPUTS
System.Boolean. Whether the runtime advertises raster depth selection.
#>
function Get-VirageRasterDepthSupport {
    param([string]$RuntimeDirectory)
    $exe=Get-Item -LiteralPath (Join-Path $RuntimeDirectory 'virage-print.exe')
    $key=$exe.FullName+'|'+$exe.LastWriteTimeUtc.Ticks+'|'+$exe.Length
    if(-not $script:featureCache.ContainsKey($key)) {
        $help=Invoke-VirageQuery $RuntimeDirectory 'virage-print.exe' @('--help') @(0,2)
        $script:featureCache[$key]=($help.Output+$help.Error).Contains('--raster-depth')
    }
    return [bool]$script:featureCache[$key]
}
$script:previewFeatureCache=@{}
<#
.SYNOPSIS
Checks which native layout and thumbnail operations the GUI can request.

.DESCRIPTION
Inspects native help, cached by executable path, timestamp, and size. With no switches, checks
for both layout and thumbnail queries.

.PARAMETER RuntimeDirectory
Directory containing the VirageRIP executable and its supporting runtime data.

.PARAMETER Clipping
Checks for clipping to the printable area.

.PARAMETER MirrorAxis
Checks for explicit mirror-axis selection.

.PARAMETER ViewCoordinates
Checks for placement in preview coordinates.

.PARAMETER ViewOrigin
Checks whether native help documents the printable top-left origin for view coordinates.

.PARAMETER FixedDrop
Checks for fixed-drop selection in the requested dither algorithm.

.PARAMETER DitherAlgorithm
Native dither ID used to refine the fixed-drop check.

.PARAMETER StretchPage
Checks for stretching to the printable area.

.PARAMETER Negative
Checks for negative image output.

.PARAMETER LargeThumbnail
Checks for thumbnails with a longer edge and a capped total pixel count.

.PARAMETER FullRotation
Checks for explicit 0, 90, 180, and 270 degree rotation.

.PARAMETER Resampling
Checks for named resampling algorithms on the native switch.

.INPUTS
None.

.OUTPUTS
System.Boolean. Whether the runtime advertises the requested feature.
#>
function Get-ViragePreviewSupport {
    param([string]$RuntimeDirectory,[switch]$Clipping,[switch]$MirrorAxis,[switch]$ViewCoordinates,[switch]$ViewOrigin,[switch]$FixedDrop,[string]$DitherAlgorithm,[switch]$StretchPage,[switch]$Negative,[switch]$FullRotation,[switch]$Resampling,[switch]$LargeThumbnail)
    $exe=Get-Item -LiteralPath (Join-Path $RuntimeDirectory 'virage-print.exe')
    $key=$exe.FullName+'|'+$exe.LastWriteTimeUtc.Ticks+'|'+$exe.Length
    if(-not $script:previewFeatureCache.ContainsKey($key)){
        $help=Invoke-VirageQuery $RuntimeDirectory 'virage-print.exe' @('--help') @(0,2)
        $script:previewFeatureCache[$key]=$help.Output+$help.Error
    }
    $options=$script:previewFeatureCache[$key]
    if($FixedDrop){
        if($DitherAlgorithm -in @('OrderedNew','Adaptive')){
            $algorithm=[regex]::Escape($DitherAlgorithm)
            return $options -match ('(?m)^\s*--fixed-drop[^\r\n]*\r?\n[ \t]+\([^\r\n]*\b'+$algorithm+'\b')
        }
        return $options.Contains('--fixed-drop')
    }
    if($LargeThumbnail){return $options.Contains('--preview-max N (16 to 8192)')}
    if($Resampling){return $options.Contains('--resample[=auto|')}
    if($FullRotation){return $options.Contains('--rotate auto|0|90|180|270')}
    if($StretchPage){return $options.Contains('--stretch-to-printable')}
    if($Negative){return $options.Contains('--negative')}
    if($Clipping){return $options.Contains('--clip-to-printable')}
    if($MirrorAxis){return $options.Contains('--mirror-axis')}
    if($ViewCoordinates){return $options.Contains('--view-coordinates')}
    if($ViewOrigin){return $options -match '(?m)^[ \t]+--view-coordinates[^\r\n]*\(default: printable top-left\)'}
    return $options.Contains('--layout-info') -and $options.Contains('--preview ')
}
$script:cancelFeatureCache=@{}
<#
.SYNOPSIS
Checks which native print cancellation operations the runtime exposes.

.DESCRIPTION
Checks native help for the named cancellation event option and caches the result for the
executable.

.PARAMETER RuntimeDirectory
Directory containing the VirageRIP executable and its supporting runtime data.

.INPUTS
None.

.OUTPUTS
System.Boolean. Whether the runtime advertises cancellation via a named event.
#>
function Get-VirageCancelSupport {
    param([string]$RuntimeDirectory)
    $exe=Get-Item -LiteralPath (Join-Path $RuntimeDirectory 'virage-print.exe')
    $key=$exe.FullName+'|'+$exe.LastWriteTimeUtc.Ticks+'|'+$exe.Length
    if(-not $script:cancelFeatureCache.ContainsKey($key)){
        $help=Invoke-VirageQuery $RuntimeDirectory 'virage-print.exe' @('--help') @(0,2)
        $script:cancelFeatureCache[$key]=($help.Output+$help.Error).Contains('--cancel-event')
    }
    return [bool]$script:cancelFeatureCache[$key]
}
<#
.SYNOPSIS
Queries available fixed drop codes for the current printer mode.

.DESCRIPTION
Refresh the result after changing the resolution or another setting that affects the native mode. Preserve native drop codes when filtering unavailable entries.

.PARAMETER RuntimeDirectory
Directory containing virage-print.exe and its data.

.PARAMETER Arguments
Native argument values that identify the print mode. The function appends the mode-info switch.

.PARAMETER RasterDpiY
Optional reference that receives the vertical raster DPI of the print mode.

.INPUTS
None.

.OUTPUTS
System.Management.Automation.PSCustomObject. Available drop records with codes, labels, and
relative volumes.
#>
function Get-VirageModeDropChoices {
    param([string]$RuntimeDirectory,[string[]]$Arguments,[ref]$RasterDpiY)
    $result=Invoke-VirageQuery $RuntimeDirectory 'virage-print.exe' ($Arguments+@('--mode-info'))
    if($null -ne $RasterDpiY -and $result.Output -match '\bdpi=\d+x(\d+)\b'){$RasterDpiY.Value=[int]$Matches[1]}
    if($result.Output -match 'drops=(\d+) \[([^\]]+)\]'){
        $count=[int]$Matches[1]
        $values=$Matches[2] -split '\s+'
        $rows=@(for($index=0;$index -lt [math]::Min($count,$values.Count);$index++){
            $volume=[double]::Parse($values[$index],[cultureinfo]::InvariantCulture)
            if($volume -gt 0){[pscustomobject]@{Value=[string]($index+1); Volume=$volume}}
        })
        if(-not $rows){return}
        $volumes=@($rows.Volume|Sort-Object -Unique)
        $sizes=switch($volumes.Count){
            1{'Единственный размер'}
            2{'Малая';'Крупная'}
            3{'Малая';'Средняя';'Крупная'}
        }
        foreach($row in $rows){
            $rank=[array]::IndexOf($volumes,$row.Volume)
            $label=Get-VirageText (@($sizes)[$rank])
            [pscustomobject]@{Value=$row.Value; Size=$label; Label=('{0} ({1})' -f $label,$row.Value)}
        }
    }
}
<#
.SYNOPSIS
Returns the fixed-drop entries appropriate for populating the GUI selector.

.DESCRIPTION
Checks whether the selected dither supports fixed drops before querying the driver and
resolution.

.PARAMETER RuntimeDirectory
Directory containing the VirageRIP executable and its supporting runtime data.

.PARAMETER Driver
Stable printer driver ID from the runtime catalog.

.PARAMETER Resolution
Native resolution ID, including any pass or weave suffix.

.PARAMETER DitherAlgorithm
Native dither ID checked for fixed-drop eligibility.

.INPUTS
None.

.OUTPUTS
System.Management.Automation.PSCustomObject. Available fixed-drop records for the selected
mode.
#>
function Get-VirageFixedDropChoices {
    param([string]$RuntimeDirectory,[string]$Driver,[string]$Resolution,[string]$DitherAlgorithm)
    if(-not (Get-ViragePreviewSupport $RuntimeDirectory -FixedDrop -DitherAlgorithm $DitherAlgorithm)){return}
    Get-VirageModeDropChoices $RuntimeDirectory @('--driver',$Driver,'--resolution',$Resolution,'--dither',$DitherAlgorithm)
}
<#
.SYNOPSIS
Assembles the printable choices and defaults for the selected printer and black ink.

.DESCRIPTION
Uses native option discovery and XML labels to populate the print controls. An unavailable
black ink selection falls back to Installed.

.PARAMETER RuntimeDirectory
Directory containing the driver catalog and native executable.

.PARAMETER Driver
Stable printer driver ID from the catalog.

.PARAMETER Black
Black ink position to query. Installed uses the driver's installed-ink mode.

.INPUTS
None.

.OUTPUTS
System.Management.Automation.PSCustomObject. The driver's print choices and runtime feature
flags.

.COMPONENT
VirageRIP Native Runtime
#>
function Get-VirageCapabilities {
    param([string]$RuntimeDirectory, [string]$Driver, [string]$Black = 'Installed')
    $result = Invoke-VirageQuery $RuntimeDirectory 'virage-print.exe' @('--driver',$Driver,'--black','Installed','--list-options')
    $inkSets=[regex]::Match($result.Output,'(?m)^InkSet:[ \t]*([^\r\n]*)').Groups[1].Value -split '\s+'
    $blackPositions=@('Installed')
    foreach($position in 'Photo','Matte'){
        if($inkSets -match $position){$blackPositions+=$position}
    }
    if($Black -notin $blackPositions){$Black='Installed'}
    if($Black -ne 'Installed'){
        $result=Invoke-VirageQuery $RuntimeDirectory 'virage-print.exe' @('--driver',$Driver,'--black',$Black,'--list-options')
    }
    $options = @{}; $slots = @(); $ranges=@{}; $headInkSet=''; $pageMaximumMm=$null
    foreach ($line in ($result.Output -split '\r?\n')) {
        if($line -cmatch '^PageSizeMaximum: ([\d.]+) ([\d.]+)$'){
            $width=[decimal]::Parse($Matches[1],[cultureinfo]::InvariantCulture)
            $height=[decimal]::Parse($Matches[2],[cultureinfo]::InvariantCulture)
            if($width -gt 0 -and $height -gt 0){
                $pageMaximumMm=@{WidthMm=$width*25.4d/72;HeightMm=$height*25.4d/72}
            }
            continue
        }
        if($line -cmatch '^Advanced ([A-Za-z]+) ([-+\d.eE]+) ([-+\d.eE]+)$'){
            $ranges[$Matches[1]]=@([decimal]::Parse($Matches[2],[cultureinfo]::InvariantCulture),[decimal]::Parse($Matches[3],[cultureinfo]::InvariantCulture))
            continue
        }
        if ($line -match '^([A-Za-z]+):\s*(.*)$') {
            $name = $Matches[1]; $text = $Matches[2]
            if ($name -eq 'Head') {
                if ($text -match '^(\S+).*\[([^\]]+)\]') {
                    $headInkSet=$Matches[1]
                    $slots=@($Matches[2] -split ',')
                }
                continue
            }
            $options[$name] = @($text -split '\s+' | Where-Object { $_ } | ForEach-Object { $_.TrimEnd('*') } | Where-Object { $_ -ne 'None' })
        }
    }
    if (-not $options.ContainsKey('InputSlot')) { throw (Get-VirageText 'RIP не вернул физические источники подачи.') }
    $options['InputSlot'] = @($options['InputSlot'] | Where-Object { Test-ViragePhysicalSource $_ })
    if ($options['InputSlot'].Count -eq 0) { throw (Get-VirageText 'У модели нет физического источника подачи.') }
    $pages = Invoke-VirageQuery $RuntimeDirectory 'virage-options.exe' @($Driver)
    $pageIds = @()
    foreach ($line in ($pages.Output -split '\r?\n')) {
        if ($line.Contains("{'PageSize'}") -and $line -match '\[qw\((.*?)\)\]') {
            $pageIds = @($Matches[1] -split '\s+' | Where-Object { $_ } | ForEach-Object { $_.TrimStart('+') })
            break
        }
    }
    if (-not $options.ContainsKey('Resolution') -or -not $pageIds.Count -or -not $slots.Count) { throw (Get-VirageText 'Не удалось получить полный каталог параметров модели.') }
    return [pscustomobject]@{ Driver = $Driver; Black = $Black; BlackPositions = $blackPositions; FeedLabels=(Get-VirageFeedCatalog $RuntimeDirectory $Driver); Options = $options; Advanced=(Get-VirageAdvancedPrintChoices $RuntimeDirectory $Driver $ranges $options); Pages = $pageIds; PageMaximumMm=$pageMaximumMm; Slots = $slots; PrnChannels=@(Get-ViragePrnChannelMap $RuntimeDirectory $Driver $headInkSet $slots); RasterDepthSupported=(Get-VirageRasterDepthSupport $RuntimeDirectory); PreviewSupported=(Get-ViragePreviewSupport $RuntimeDirectory); LargeThumbnailSupported=(Get-ViragePreviewSupport $RuntimeDirectory -LargeThumbnail); ResamplingSupported=(Get-ViragePreviewSupport $RuntimeDirectory -Resampling); ClippingSupported=(Get-ViragePreviewSupport $RuntimeDirectory -Clipping); StretchPageSupported=(Get-ViragePreviewSupport $RuntimeDirectory -StretchPage); NegativeSupported=(Get-ViragePreviewSupport $RuntimeDirectory -Negative); MirrorAxisSupported=(Get-ViragePreviewSupport $RuntimeDirectory -MirrorAxis); ViewCoordinatesSupported=(Get-ViragePreviewSupport $RuntimeDirectory -ViewCoordinates); ViewOriginSupported=(Get-ViragePreviewSupport $RuntimeDirectory -ViewOrigin) }
}
<#
.SYNOPSIS
Formats a number with a culture-independent decimal separator for the native command line.

.DESCRIPTION
Uses the invariant culture so Windows regional settings cannot change decimal syntax.

.PARAMETER Value
Numeric value to serialize for the RIP.

.INPUTS
None.

.OUTPUTS
System.String. Culture-independent numeric argument text.
#>
function ConvertTo-VirageNumber {
    param([object]$Value)
    ([double]$Value).ToString('0.########', [cultureinfo]::InvariantCulture)
}
<#
.SYNOPSIS
Appends the active profile and blending switches to the existing native argument list.

.DESCRIPTION
Selects the profile arguments applicable to the job and appends them in place.

.PARAMETER s
Job settings containing the profile and blend selections.

.PARAMETER Arguments
Mutable argument list to extend.

.INPUTS
None.
#>
function Add-VirageProfileArguments($s,[Collections.Generic.List[string]]$Arguments) {
    if ([int]$s.Gamma -ne $s.Gamma -or $s.Gamma -lt -15 -or $s.Gamma -gt 15) { throw (Get-VirageText 'Gamma: целое число от -15 до +15.') }
    if ([int]$s.Limit -ne $s.Limit -or $s.Limit -lt -50 -or $s.Limit -gt 50) { throw (Get-VirageText 'Ink Limit: целое число от -50 до +50.') }
    for ($k = 0; $k -lt 3; $k++) {
        $path = [string]$s.Curves[$k]
        if ($k -eq 0 -and -not $path) { throw (Get-VirageText 'Выберите первый профиль.') }
        if ($path -and -not (Test-Path -LiteralPath $path -PathType Leaf)) { throw ((Get-VirageText 'Профиль не найден: ') + $path) }
        $Arguments.Add('--ripCurve' + ($k + 1)); $Arguments.Add($(if ($path) { $path } else { '-' }))
        for ($r = 0; $r -lt 3; $r++) {
            $weight = [double]$s.Weights[$k][$r]
            if ($weight -lt 0 -or $weight -gt 100) { throw (Get-VirageText 'Веса смешивания: от 0 до 100.') }
            if (-not $path -and $weight -ne 0) { throw ((Get-VirageText 'Для профиля ') + ($k + 1) + (Get-VirageText ' указан вес, но не выбран файл.')) }
            $Arguments.Add('--ripBlend' + ($k + 1) + @('H','M','S')[$r]); $Arguments.Add((ConvertTo-VirageNumber $weight))
        }
    }
    for ($r = 0; $r -lt 3; $r++) {
        $sum = [double]$s.Weights[0][$r] + [double]$s.Weights[1][$r] + [double]$s.Weights[2][$r]
        if ([math]::Abs($sum - 100) -gt 0.000001) { throw ((Get-VirageText 'Сумма весов в области «') + @((Get-VirageText 'Света'),(Get-VirageText 'Полутона'),(Get-VirageText 'Тени'))[$r] + (Get-VirageText '» должна быть 100, сейчас ') + $sum + '.') }
    }
    $Arguments.Add('--ripGamma'); $Arguments.Add([string]$s.Gamma); $Arguments.Add('--ripLimit'); $Arguments.Add([string]$s.Limit)
}

<#
.SYNOPSIS
Resolves the active curve channels for annotating the decoded PRN raster.

.DESCRIPTION
Determines which profile channels should be marked active in the raster viewer.
Reuses the last result while the executable, options and input curve files remain the same.

.PARAMETER RuntimeDirectory
Directory containing the VirageRIP executable and its supporting runtime data.

.PARAMETER Settings
Job settings used to determine the active profile and channel selection.

.INPUTS
None.

.OUTPUTS
System.String. One profile channel name for each nonzero curve.
#>
function Get-ViragePrnProfileChannels([string]$RuntimeDirectory,[hashtable]$Settings) {
    $arguments=[Collections.Generic.List[string]]::new()
    $arguments.AddRange([string[]]@('--driver',$Settings.Driver,'--black',$Settings.Black))
    Add-VirageProfileArguments $Settings $arguments
    $engine=Get-Item -LiteralPath (Join-Path $RuntimeDirectory 'virage-print.exe')
    $files=@($engine)
    foreach($curve in $Settings.Curves){
        if($curve){$files+=Get-Item -LiteralPath $curve}
    }
    $stamps=@(foreach($file in $files){$file.FullName;$file.LastWriteTimeUtc.Ticks;$file.Length})
    $key=($arguments.ToArray()+$stamps) -join [char]0
    if($script:prnProfileChannelCache -and $script:prnProfileChannelCache.Key -ceq $key){
        return $script:prnProfileChannelCache.Channels
    }

    $path=Join-Path ([IO.Path]::GetTempPath()) ('ViragePrnProfile-'+[guid]::NewGuid().ToString('N')+'.tiragecurves')
    $arguments.AddRange([string[]]@('--export-profile',$path))
    try {
        $null=Invoke-VirageQuery $RuntimeDirectory 'virage-print.exe' $arguments.ToArray()
        $profile=Read-VirageXml $path
        $channels=@(foreach($slot in $profile.SelectNodes('/tirageCurveSet/input/slot[curve/sequence]')){
            $sequence=$slot.SelectSingleNode('curve/sequence')
            foreach($sample in ($sequence.InnerText.Trim() -split '\s+')){
                if([double]::Parse($sample,[cultureinfo]::InvariantCulture) -gt 0){
                    $slot.GetAttribute('name')
                    break
                }
            }
        })
        $script:prnProfileChannelCache=@{Key=$key;Channels=$channels}
        return $channels
    } finally {
        [IO.File]::Delete($path)
    }
}

<#
.SYNOPSIS
Maps decoder channel indices to the selected printer's ink slots from XML.

.DESCRIPTION
The mapping uses native ESC/P2 colour codes so list position alone does not determine the channel.

.PARAMETER RuntimeDirectory
Directory containing the VirageRIP executable and its supporting runtime data.

.PARAMETER Driver
Stable printer driver ID from the runtime catalog.

.PARAMETER InkSet
Native ink-set ID for resolving the model's channel layout.

.PARAMETER Slots
Ink-slot names associated with the selected print mode.

.INPUTS
None.

.OUTPUTS
System.Management.Automation.PSCustomObject. One Name, ProfileName, and Index record per mapped
slot.
#>
function Get-ViragePrnChannelMap($RuntimeDirectory,$Driver,$InkSet,[string[]]$Slots) {
    $inkGroup=Get-VirageModelDataXml $RuntimeDirectory $Driver 'inkGroup'
    $ink=$inkGroup.SelectNodes('//*[local-name()="InkName"]') |
        Where-Object {$_.GetAttribute('name') -ceq $InkSet} | Select-Object -First 1
    if(-not $ink){return}
    $channels=$ink.SelectNodes('*[local-name()="Channels"]/*[local-name()="channel"]') |
        Sort-Object {[int]$_.GetAttribute('index')}
    $subchannels=@(foreach($channel in $channels){$channel.SelectNodes('*[local-name()="subchannel"]')})
    if($subchannels.Count -ne $Slots.Count){return}
    # ESC/P2 command color bytes mapped to virage-unprint's sequential indices.
    $indices=@{0=0;1=1;2=2;4=3;5=13;7=8;8=9;9=10;10=12;11=14;16=6;17=4;18=5;36=7;48=11;64=16;65=17;66=18;68=19}
    for($i=0;$i -lt $Slots.Count;$i++){
        $subchannel=$subchannels[$i]
        $number=[int]$subchannel.GetAttribute('subchannel')
        $code=([int]$subchannel.GetAttribute('color')) -bor ([math]::Max(0,$number) -shl 4)
        [pscustomobject]@{Name=$Slots[$i]; ProfileName=$subchannel.GetAttribute('name'); Index=$indices[$code]}
    }
}

<#
.SYNOPSIS
Builds the native print command line from the current GUI settings.

.DESCRIPTION
Converts displayed dimensions to points and selects the output arguments for the requested transport.

.PARAMETER Settings
GUI job settings, including the selected driver, mode, source image, placement, and transport.

.PARAMETER Capabilities
Capabilities already loaded for the same driver and black ink selection.

.PARAMETER ForPreview
Builds arguments for geometry queries without print output and profile settings.

.INPUTS
None.

.OUTPUTS
System.String[]. The ordered native argument vector as a single array.

.COMPONENT
VirageRIP Native Runtime
#>
function New-VirageJobArguments {
    param([hashtable]$Settings, $Capabilities, [switch]$ForPreview)
    $s = $Settings
    if (-not (Test-Path -LiteralPath $s.Input -PathType Leaf)) { throw (Get-VirageText 'Выберите существующий TIFF, PGM или PPM.') }
    if ($s.Driver -ne $Capabilities.Driver -or $s.Black -ne $Capabilities.Black) { throw (Get-VirageText 'Сначала обновите параметры выбранной модели.') }
    foreach ($pair in @(@('Resolution','Resolution'),@('Media','MediaType'),@('Slot','InputSlot'),@('Dither','DitherAlgorithm'),@('Direction','PrintingDirection'))) {
        if (@($Capabilities.Options[$pair[1]]) -notcontains $s[$pair[0]]) { throw ((Get-VirageText 'Недоступное значение: ') + $pair[0] + ' = ' + $s[$pair[0]]) }
    }
    if (-not (Test-ViragePhysicalSource $s.Slot)) { throw (Get-VirageText 'Выберите физический источник подачи.') }
    if ($Capabilities.Pages -notcontains $s.Page) { throw (Get-VirageText 'Размер бумаги недоступен для модели.') }
    $page = $s.Page
    if ($page -eq 'Custom') {
        if ($s.WidthMm -le 0 -or $s.HeightMm -le 0) { throw (Get-VirageText 'Укажите размер листа в миллиметрах.') }
        $page = (ConvertTo-VirageNumber ($s.WidthMm * 72 / 25.4)) + 'x' + (ConvertTo-VirageNumber ($s.HeightMm * 72 / 25.4))
    }
    if (-not $ForPreview -and ($s.Copies -lt 1 -or $s.Copies -gt 999)) { throw (Get-VirageText 'Количество копий: от 1 до 999.') }
    if ($s.Dpi -le 0) { throw (Get-VirageText 'PPI изображения должно быть больше нуля.') }
    if (@('auto','0','90','180','270') -notcontains $s.Rotation -or ($s.Rotation -eq 'auto' -and -not $s.Fit)) { throw (Get-VirageText 'Автоповорот работает вместе с подгонкой под лист.') }
    $args = New-Object 'System.Collections.Generic.List[string]'
    foreach ($value in @('--driver',$s.Driver,'--resolution',$s.Resolution,'--media',$s.Media,'--slot',$s.Slot,'--dither',$s.Dither,'--direction',$s.Direction,'--black',$s.Black,'--page',$page,'--dpi',(ConvertTo-VirageNumber $s.Dpi),'--rotate',$s.Rotation,'--input',$s.Input)) { $args.Add([string]$value) }
    if($s.ContainsKey('Negative') -and $s.Negative){$args.Add('--negative')}
    if($s.ContainsKey('FixedDrop') -and $s.FixedDrop){
        $args.Add('--fixed-drop');$args.Add([string]$s.FixedDrop)
    }
    if($s.ContainsKey('Crop') -and @($s.Crop).Count){
        if(@($s.Crop).Count -ne 4){throw 'Invalid crop rectangle'}
        for($i=0;$i -lt 4;$i++){if($s.Crop[$i] -ne [int]$s.Crop[$i] -or $s.Crop[$i] -lt $(if($i -lt 2){0}else{1})){throw 'Invalid crop rectangle'}}
        $args.Add('--crop-pixels');$args.Add(($s.Crop -join ','))
    }
    $depth=$(if($s.ContainsKey('RasterDepth')){[string]$s.RasterDepth}else{'auto'})
    if(@('auto','8','16') -notcontains $depth){throw (Get-VirageText 'Разрядность растра: как в файле, 8 или 16 бит.')}
    if($depth -ne 'auto'){
        if(-not $Capabilities.PSObject.Properties['RasterDepthSupported'] -or -not $Capabilities.RasterDepthSupported){throw (Get-VirageText 'Для ручного выбора 8/16 бит сначала пересоберите RIP. Текущий EXE берёт разрядность из файла.')}
        $args.Add('--raster-depth');$args.Add($depth)
    }
    if($s.ContainsKey('Advanced')){
        foreach($name in ($s.Advanced.Keys | Sort-Object)){
            $value=[string]$s.Advanced[$name]
            if(-not $Capabilities.PSObject.Properties['Advanced'] -or -not $Capabilities.Advanced.ContainsKey($name) -or
                @($Capabilities.Advanced[$name] | ForEach-Object {$_.Value}) -notcontains $value){
                throw ((Get-VirageText 'Недоступное значение: ') + $name + ' = ' + $value)
            }
            $args.Add('--set')
            $args.Add($name+'='+$value)
        }
    }
    if($s.ContainsKey('Flip') -and $s.Flip){
        if($Capabilities.PSObject.Properties['MirrorAxisSupported'] -and $Capabilities.MirrorAxisSupported){
            $args.Add('--mirror-axis')
            $args.Add($(if($s.ContainsKey('ViewTurned') -and $s.ViewTurned){'vertical'}else{'horizontal'}))
        }else{$args.Add('--flip')}
    }
    $stretch=$s.ContainsKey('StretchPage') -and $s.StretchPage
    if($stretch){$args.Add('--stretch-to-printable')}
    if ($s.Fit) { $args.Add('--fit-page') }
    $allowClipping=-not $stretch -and -not $s.Fit -and $Capabilities.PSObject.Properties['ClippingSupported'] -and $Capabilities.ClippingSupported
    if($allowClipping){$args.Add('--clip-to-printable')}
    if(-not $stretch -and -not $s.Fit -and $s.ContainsKey('ViewTurned') -and $s.ViewTurned){
        if($s.Position -and $s.ContainsKey('ViewCoordinates') -and $s.ViewCoordinates){
            if(-not $Capabilities.PSObject.Properties['ViewCoordinatesSupported'] -or -not $Capabilities.ViewCoordinatesSupported){
                throw 'The installed print engine does not support view coordinates. Rebuild VirageRIP Light.'
            }
            $args.Add('--view-coordinates')
        }elseif(-not $s.Position -and $allowClipping -and $Capabilities.PSObject.Properties['ViewOriginSupported'] -and $Capabilities.ViewOriginSupported){
            $args.Add('--view-coordinates')
        }
    }
    if ($s.Position -and -not $s.Fit) {
        if(-not $allowClipping -and ($s.LeftMm -lt 0 -or $s.TopMm -lt 0)){
            throw 'The installed print engine does not support signed placement. Rebuild VirageRIP Light.'
        }
        $args.Add('--left'); $args.Add((ConvertTo-VirageNumber ($s.LeftMm * 72 / 25.4)))
        $args.Add('--top'); $args.Add((ConvertTo-VirageNumber ($s.TopMm * 72 / 25.4)))
    }
    if($ForPreview){return ,$args.ToArray()}
    if($s.ContainsKey('Resampling') -and $s.Resampling -and $s.Resampling -ne 'driver'){
        if($s.Resampling -notin @('auto','nearest','bilinear','mitchell','lanczos3')){throw 'Invalid resampling method'}
        if(-not $Capabilities.PSObject.Properties['ResamplingSupported'] -or -not $Capabilities.ResamplingSupported){
            throw (Get-VirageText 'Resample.UpdateEngine')
        }
        if($s.Mode -eq 'Chart' -and $s.Resampling -ne 'nearest'){throw (Get-VirageText 'Resample.Chart')}
        $args.Add('--resample='+$s.Resampling)
    }
    $args.Add('--copies');$args.Add([string]$s.Copies)
    switch ($s.Mode) {
        'Profile' { Add-VirageProfileArguments $s $args }
        'Single' {
            if ($Capabilities.Slots -notcontains $s.CalSlot) { throw (Get-VirageText 'Выберите канал калибровки.') }
            $args.Add('--cal-slot'); $args.Add($s.CalSlot)
        }
        'Chart' { $args.Add('--cal-image') }
        default { throw (Get-VirageText 'Неизвестный режим печати.') }
    }
    if ($s.Mode -ne 'Profile') {
        if ($s.CalLimit -lt 0 -or $s.CalLimit -gt 100) { throw (Get-VirageText 'Калибровочный лимит: от 0 до 100.') }
        $args.Add('--ripCalLimit'); $args.Add([string]$s.CalLimit)
    }
    switch ($s.Transport) {
        'TCP' {
            if (-not $s.Host -or [Uri]::CheckHostName($s.Host.Trim()) -eq [UriHostNameType]::Unknown) { throw (Get-VirageText 'Укажите IP-адрес или имя принтера без http:// и номера порта.') }
            if ($s.Port -lt 1 -or $s.Port -gt 65535) { throw (Get-VirageText 'TCP-порт: от 1 до 65535.') }
            $args.Add('--host'); $args.Add($s.Host.Trim()); $args.Add('--port'); $args.Add([string]$s.Port)
        }
        'USB' { if (-not $s.Usb) { throw (Get-VirageText 'Выберите USB-принтер или укажите его точный идентификатор.') }; $args.Add('--usb'); $args.Add($s.Usb) }
        'RAW' { if (-not $s.Queue) { throw (Get-VirageText 'Выберите очередь Windows.') }; $args.Add('--printer'); $args.Add($s.Queue) }
        'File' {
            if (-not $s.Output) { throw (Get-VirageText 'Укажите выходной PRN-файл на вкладке «Соединение».') }
            $outputPath = [IO.Path]::GetFullPath($s.Output)
            if (-not (Test-Path -LiteralPath ([IO.Path]::GetDirectoryName($outputPath)) -PathType Container)) { throw (Get-VirageText 'Выходная папка не существует.') }
            if ([IO.Path]::GetFullPath($s.Input) -eq $outputPath) { throw (Get-VirageText 'Входной и выходной файлы должны различаться.') }
            $args.Add('--output'); $args.Add($outputPath)
        }
        default { throw (Get-VirageText 'Выберите способ отправки.') }
    }
    return ,$args.ToArray()
}
<#
.SYNOPSIS
Formats an executable and its arguments as a copyable PowerShell command.

.DESCRIPTION
Quotes paths and argument values for pasting the resulting command into PowerShell.

.PARAMETER Executable
Path to the executable displayed in the command.

.PARAMETER Arguments
Individual argument values in invocation order.

.INPUTS
None.

.OUTPUTS
System.String. Copyable PowerShell invocation.
#>
function Format-ViragePowerShellCommand {
    param([string]$Executable, [string[]]$Arguments)
    '& ' + ((@($Executable) + $Arguments | ForEach-Object { "'" + $_.Replace("'", "''") + "'" }) -join ' ')
}
<#
.SYNOPSIS
Normalizes profile blend weights into the integer percentages used by the GUI.

.DESCRIPTION
Returns three entries totalling 100 with inactive entries set to zero.

.PARAMETER Weights
Current integer blend percentages in profile order.

.PARAMETER ActiveCount
Number of active profiles, from one to three.

.INPUTS
None.

.OUTPUTS
System.Int32[]. Three normalized profile weights.
#>
function Get-VirageNormalizedBlend {
    param([int[]]$Weights,[int]$ActiveCount)
    if($ActiveCount -lt 1 -or $ActiveCount -gt 3){throw (Get-VirageText 'Количество активных профилей: от 1 до 3.')}
    $result=[int[]]@(0,0,0)
    for($i=0;$i -lt [math]::Min($ActiveCount,$Weights.Count);$i++){$result[$i]=[math]::Min(100,[math]::Max(0,$Weights[$i]))}
    if($ActiveCount -eq 1){$result[0]=100;return ,$result}
    $total=0;for($i=0;$i -lt $ActiveCount;$i++){$total+=$result[$i]}
    if($total -eq 0){$result[0]=100;return ,$result}
    if($total -lt 100){$result[$ActiveCount-1]+=100-$total;return ,$result}
    $excess=$total-100
    for($i=$ActiveCount-1;$i -ge 0 -and $excess -gt 0;$i--){$removed=[math]::Min($result[$i],$excess);$result[$i]-=$removed;$excess-=$removed}
    return ,$result
}
<#
.SYNOPSIS
Changes one blend weight and redistributes the remaining percentage within its group.

.DESCRIPTION
Transfers the change among the other active profiles while keeping the total at 100.

.PARAMETER Weights
Current integer blend percentages in profile order.

.PARAMETER ChangedIndex
Zero-based index of the active profile being edited.

.PARAMETER RequestedValue
Desired integer percentage, limited to 0 through 100.

.PARAMETER ActiveCount
Number of active profiles, from one to three.

.INPUTS
None.

.OUTPUTS
System.Int32[]. Three profile weights after redistributing the change.
#>
function Set-VirageBlendWeight {
    param([int[]]$Weights,[int]$ChangedIndex,[int]$RequestedValue,[int]$ActiveCount)
    if($ChangedIndex -lt 0 -or $ChangedIndex -ge $ActiveCount){throw (Get-VirageText 'Неактивный профиль смешивания.')}
    $result=Get-VirageNormalizedBlend $Weights $ActiveCount
    $desired=[math]::Min(100,[math]::Max(0,$RequestedValue));$delta=$desired-$result[$ChangedIndex];$remaining=[math]::Abs($delta)
    for($offset=1;$offset -lt $ActiveCount -and $remaining -gt 0;$offset++){
        $target=($ChangedIndex+$offset)%$ActiveCount
        if($delta -gt 0){
            $transfer=[math]::Min($result[$target],$remaining);$result[$target]-=$transfer;$result[$ChangedIndex]+=$transfer
        }else{
            $transfer=[math]::Min(100-$result[$target],$remaining);$result[$target]+=$transfer;$result[$ChangedIndex]-=$transfer
        };$remaining-=$transfer
    }
    return ,$result
}
<#
.SYNOPSIS
Builds the native argument list for querying the layout or generating a thumbnail.

.DESCRIPTION
Clones the settings before removing print-only options. A thumbnail query also drops the
placement and transforms applied by the viewer.

.PARAMETER Settings
Current GUI print and layout settings.

.PARAMETER Capabilities
Capabilities for the selected driver and black ink.

.PARAMETER Kind
Thumbnail writes a preview image. Layout queries the print geometry.

.PARAMETER ThumbnailPath
Destination for a thumbnail request.

.INPUTS
None.

.OUTPUTS
System.String[]. The ordered argument vector for the preview query.

.COMPONENT
VirageRIP Native Runtime
#>
function New-ViragePreviewArguments {
    param([hashtable]$Settings,$Capabilities,[ValidateSet('Thumbnail','Layout')][string]$Kind,[string]$ThumbnailPath='')
    $copy=$Settings.Clone()
    if($Kind -eq 'Thumbnail'){$copy.Crop=@();$copy.Flip=$false;$copy.Position=$false;$copy.ViewTurned=$false;$copy.StretchPage=$false}
    # Geometry is independent of profiles, calibration and output transport.
    $native=New-VirageJobArguments $copy $Capabilities -ForPreview
    $result=New-Object 'Collections.Generic.List[string]'
    $result.AddRange([string[]]$native)
    if($Kind -eq 'Thumbnail'){
        if(-not $ThumbnailPath){throw (Get-VirageText 'Не задан файл уменьшенного предпросмотра.')}
        $result.Add('--preview');$result.Add($ThumbnailPath);$result.Add('--preview-max')
        $result.Add($(if($Capabilities.LargeThumbnailSupported){'8192'}else{'768'}))
    }else{$result.Add('--layout-info')}
    return ,$result.ToArray()
}
<#
.SYNOPSIS
Checks the selected Windows RAW queue through the native runtime.

.DESCRIPTION
Uses the Windows queue configuration to check a USB device or RAW TCP endpoint. Returns
Unverified for an unsupported or unrecognized port.

.PARAMETER RuntimeDirectory
Directory containing the VirageRIP executable and its supporting runtime data.

.PARAMETER Queue
Exact Windows print queue name.

.INPUTS
None.

.OUTPUTS
System.String. Connected, Offline, MissingQueue, or Unverified.
#>
function Get-VirageRawQueueConnection([string]$RuntimeDirectory,[string]$Queue) {
    $printer=Get-Printer -ErrorAction Stop | Where-Object Name -eq $Queue | Select-Object -First 1
    if(-not $printer){return 'MissingQueue'}
    $port=[string]$printer.PortName
    if($port -match '^USB\d+$'){
        $devices=Invoke-VirageQuery $RuntimeDirectory 'virage-print.exe' @('--list-usb')
        $pattern='(?m)^\s+instance:[ \t]+USBPRINT\\[^\r\n]+[\\&]'+[regex]::Escape($port)+'[ \t]*\r?$'
        if($devices.Output -match $pattern){return 'Connected'}
        return 'Offline'
    }

    $endpoint=Get-CimInstance -ClassName Win32_TCPIPPrinterPort -OperationTimeoutSec 4 -ErrorAction Stop |
        Where-Object Name -eq $port | Select-Object -First 1
    if(-not $endpoint -or $endpoint.Protocol -ne 1 -or -not $endpoint.HostAddress -or
        $endpoint.PortNumber -lt 1 -or $endpoint.PortNumber -gt 65535){return 'Unverified'}

    $client=New-Object Net.Sockets.TcpClient
    try {
        $connection=$client.ConnectAsync([string]$endpoint.HostAddress,[int]$endpoint.PortNumber)
        if($connection.Wait(3000) -and $client.Connected){return 'Connected'}
    }catch [Net.Sockets.SocketException]{
        return 'Offline'
    }catch [AggregateException]{
        if($_.Exception.GetBaseException() -isnot [Net.Sockets.SocketException]){throw}
        return 'Offline'
    }finally{$client.Dispose()}
    return 'Offline'
}

<#
.SYNOPSIS
Checks that a UDP response has the expected Epson ENPC reply header.

.DESCRIPTION
Filters incoming UDP datagrams before treating the sender as a discovery responder.

.PARAMETER Reply
Bytes received from an ENPC discovery socket.

.INPUTS
None.

.OUTPUTS
System.Boolean. Whether the discovery response matches the expected reply format.
#>
function Test-VirageEnpcReply([byte[]]$Reply) {
    if($Reply.Length -lt 12 -or $Reply.Length -gt 2048){return $false}
    if([Text.Encoding]::ASCII.GetString($Reply,0,5) -cne 'EPSON'){return $false}
    return ($Reply.Length -eq 76 -or ($Reply[5] -eq 0x71 -and $Reply[6] -eq 3))
}

<#
.SYNOPSIS
Discovers Epson network printer addresses using ENPC.

.DESCRIPTION
Collects responses by IP address so overlapping discovery responses do not duplicate a printer.

.INPUTS
None.

.OUTPUTS
System.String. One address per unique ENPC responder.
#>
function Find-VirageNetworkPrinters {
    # Use the same two Epson ENPC discovery requests as pyToneRIP.
    [byte[]]$probe=0x45,0x50,0x53,0x4f,0x4e,0x50,0,0xff,0,0,0,0,0,0,0
    [byte[]]$query=0x45,0x50,0x53,0x4f,0x4e,0x51,3,0,0,0,0x10,0,0,0,0,0
    $addresses=[Collections.Generic.HashSet[string]]::new()
    $listeners=[Collections.Generic.List[object]]::new()
    $socketFailure=$null
    try {
        $interfaces=[Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()
        foreach($nic in $interfaces){
            if($nic.OperationalStatus -ne 'Up' -or $nic.NetworkInterfaceType -eq 'Loopback'){continue}
            foreach($ip in $nic.GetIPProperties().UnicastAddresses){
                if($ip.Address.AddressFamily -ne 'InterNetwork' -or [Net.IPAddress]::IsLoopback($ip.Address)){continue}
                $client=$null
                try {
                    $local=[Net.IPEndPoint]::new($ip.Address,0)
                    $client=[Net.Sockets.UdpClient]::new($local)
                    $client.EnableBroadcast=$true
                    $targets=@([Net.IPAddress]::Broadcast)
                    if($ip.IPv4Mask -and $ip.IPv4Mask.ToString() -notin @('0.0.0.0','255.255.255.254','255.255.255.255')){
                        $bytes=$ip.Address.GetAddressBytes()
                        $mask=$ip.IPv4Mask.GetAddressBytes()
                        for($i=0;$i -lt 4;$i++){$bytes[$i]=$bytes[$i] -bor ($mask[$i] -bxor 255)}
                        $targets+= [Net.IPAddress]::new($bytes)
                    }
                    $sent=$false
                    foreach($target in $targets){
                        $endpoint=[Net.IPEndPoint]::new($target,3289)
                        # One unavailable interface or broadcast target must not hide the rest.
                        foreach($request in @($probe,$query)){
                            try{
                                [void]$client.Send($request,$request.Length,$endpoint)
                                $sent=$true
                            }catch [Net.Sockets.SocketException]{$socketFailure=$_.Exception.GetBaseException()}
                        }
                    }
                    if($sent){
                        $listeners.Add([pscustomobject]@{Socket=$client;Pending=$client.ReceiveAsync()})
                        $client=$null
                    }
                }catch [Net.Sockets.SocketException]{$socketFailure=$_.Exception.GetBaseException()}
                finally{if($client){$client.Dispose()}}
            }
        }
        if(-not $listeners.Count -and $socketFailure){throw $socketFailure}
        $clock=[Diagnostics.Stopwatch]::StartNew()
        while($listeners.Count -and $addresses.Count -lt 256 -and $clock.ElapsedMilliseconds -lt 2500){
            $remaining=[int][math]::Max(0,2500-$clock.ElapsedMilliseconds)
            $tasks=[Threading.Tasks.Task[]]@($listeners | ForEach-Object {$_.Pending})
            $index=[Threading.Tasks.Task]::WaitAny($tasks,$remaining)
            if($index -lt 0){break}
            $listener=$listeners[$index]
            if($listener.Pending.Status -ne 'RanToCompletion'){
                $listener.Socket.Dispose()
                $listeners.RemoveAt($index)
                continue
            }
            $reply=$listener.Pending.Result
            if($reply.RemoteEndPoint.Port -eq 3289 -and
                -not [Net.IPAddress]::IsLoopback($reply.RemoteEndPoint.Address) -and
                (Test-VirageEnpcReply $reply.Buffer)){
                [void]$addresses.Add($reply.RemoteEndPoint.Address.ToString())
            }
            $listener.Pending=$listener.Socket.ReceiveAsync()
        }
    }finally{
        foreach($listener in $listeners){$listener.Socket.Dispose()}
    }
    $addresses | Sort-Object
}

<#
.SYNOPSIS
Queries the printer at one network address for model name candidates.

.DESCRIPTION
Uses Windows SNMP automation to read possible model names. A responder remains usable by
address when model lookup fails.

.PARAMETER Address
IP address returned by the Epson discovery query.

.INPUTS
None.

.OUTPUTS
System.String. One model name candidate per recognized SNMP description.
#>
function Get-VirageNetworkPrinterNames([string]$Address) {
    # Windows' read-only SNMP automation for an Epson ENPC responder.
    # https://learn.microsoft.com/windows-hardware/drivers/print/isnmp-automation-interface
    $snmp=$null
    try {
        $snmp=New-Object -ComObject 'OlePrn.OleSNMP' -ErrorAction Stop
        $snmp.Open($Address,'public',1,500)
        # Epson IEEE 1284 device ID, Host Resources description, then sysDescr.
        foreach($oid in @('.1.3.6.1.4.1.1248.1.2.2.1.1.1.1.1','.1.3.6.1.2.1.25.3.2.1.3.1','.1.3.6.1.2.1.1.1.0')){
            try{
                $value=$snmp.Get($oid)
                $name=if($value -is [array]){[Text.Encoding]::ASCII.GetString([byte[]]$value)}else{[string]$value}
                if($name -match '(?i)(?:^|;)(?:MDL|MODEL):\s*([^;]+)'){$name=$Matches[1]}
                $name=$name.Trim()
                if($name -and $name.Length -le 160 -and $name -notmatch '[\x00-\x1f]'){$name}
            }catch{continue}
        }
    }catch{
        # Model lookup is optional. The discovered IP stays usable.
    }finally{
        if($snmp){
            try{$snmp.Close()}catch{}
            [void][Runtime.InteropServices.Marshal]::ReleaseComObject($snmp)
        }
    }
}

<#
.SYNOPSIS
Collects network printer information for the discovery picker.

.DESCRIPTION
Runs bounded parallel name queries and keeps the address available when no device name is
returned.

.INPUTS
None.

.OUTPUTS
System.Management.Automation.PSCustomObject. One Address, Names, and Name record per discovered
printer.
#>
function Get-VirageNetworkPrinterDetails {
    $addresses=@(Find-VirageNetworkPrinters)
    if(-not $addresses.Count){return}
    $pool=[RunspaceFactory]::CreateRunspacePool(1,[math]::Min(16,$addresses.Count))
    $queries=[Collections.Generic.List[object]]::new()
    try {
        $pool.Open()
        foreach($address in $addresses){
            $worker=[powershell]::Create()
            $query=[pscustomobject]@{Address=$address;Worker=$worker;Pending=$null}
            $queries.Add($query)
            $worker.RunspacePool=$pool
            [void]$worker.AddScript(${function:Get-VirageNetworkPrinterNames}.ToString()).AddArgument($address)
            $query.Pending=$worker.BeginInvoke()
        }
        foreach($query in $queries){
            $names=@($query.Worker.EndInvoke($query.Pending))
            $name='Epson'
            if($names.Count){
                $name=[string]$names[0]
                if($name -notmatch '^Epson\b'){$name='Epson '+$name}
            }
            [pscustomobject]@{
                Address=$query.Address
                Names=$names
                Name=$name
            }
        }
    }finally{
        foreach($query in $queries){$query.Worker.Dispose()}
        $pool.Dispose()
    }
}

<#
.SYNOPSIS
Matches reported device names to a supported catalog model.

.DESCRIPTION
Compares normalized names against the catalog and returns the driver ID when it can identify a
unique match.

.PARAMETER Names
Candidate names reported by network discovery, Windows queues, or USBPRINT.

.PARAMETER Models
Supported printer records from the runtime catalog.

.INPUTS
None.

.OUTPUTS
System.String. The stable catalog driver ID when a unique match is found.
#>
function Resolve-ViragePrinterModel([string[]]$Names,[object[]]$Models) {
    if(-not $Names -or -not $Models){return}
    <#
    .SYNOPSIS
    Normalizes a device name into a key for model comparison.

    .DESCRIPTION
    Normalizes device and catalog names, including the regional names of the 1430.

    .PARAMETER Name
    Device-reported or catalog display name.

    .INPUTS
    None.

    .OUTPUTS
    System.String. Normalized model comparison key.
    #>
    function Get-ModelKey([string]$Name){
        $name=$Name.Trim().ToLowerInvariant()
        $compact=$name -replace '[ _-]',''
        if($compact -match '^(?:epson)?(?:(?:stylusphoto)?1500w(?:/artisan1430)?|stylusphoto1500|(?:artisan)?1430)(?:series|printer)*$'){
            return 'artisan1430'
        }
        $name=$name -replace '^(?:epson\s+)+','' -replace '^escp2-',''
        $name=$name -replace '^(?:(?:stylus\s+(?:photo|pro)|sure\s*color|expression\s+(?:photo|premium)|work\s*force(?:\s+pro)?)\s+|sc[-\s]+)',''
        $name=$name -replace '\s+(?:series|printer)$',''
        return ($name -replace '[-\s]','')
    }
    $keys=@($Names | ForEach-Object {Get-ModelKey $_} | Where-Object {$_})
    $matches=@($Models | Where-Object {
        (Get-ModelKey $_.Label) -in $keys -or (Get-ModelKey $_.Value) -in $keys
    })
    if($matches.Count -eq 1){return [string]$matches[0].Value}
}

Set-Alias -Name Resolve-VirageNetworkPrinterModel -Value Resolve-ViragePrinterModel
Export-ModuleMember -Alias Resolve-VirageNetworkPrinterModel -Function Get-VirageModeDropChoices,Get-ViragePrnProfileChannels,Get-VirageFixedDropChoices,Get-VirageNetworkPrinterDetails,Get-VirageNetworkPrinterNames,Resolve-ViragePrinterModel,Get-VirageRawQueueConnection,Find-VirageNetworkPrinters,ConvertTo-VirageNativeArgument,New-VirageProcess,Invoke-VirageQuery,Get-VirageCatalog,Get-ViragePaperCatalog,Get-VirageFeedCatalog,Test-ViragePhysicalSource,Get-VirageCapabilities,ConvertTo-VirageNumber,New-VirageJobArguments,Format-ViragePowerShellCommand,Get-VirageNormalizedBlend,Set-VirageBlendWeight,Get-VirageRasterDepthSupport,Get-ViragePreviewSupport,New-ViragePreviewArguments,Get-VirageCancelSupport
