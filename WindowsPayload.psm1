# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
#requires -Version 5.1

<#
.SYNOPSIS
Shared Windows packaging functions for VirageRIP Light.

.DESCRIPTION
Internal module used by Package-Windows.ps1 and Build-InnoSetup.ps1.
It selects package files, calculates their SHA-256 checksums, creates ZIP
archives and copies files into the installer staging directory.

To read help from the project root, run:
  powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Import-Module .\WindowsPayload.psm1 -ErrorAction Stop; Get-Help New-VirageZip -Detailed"

Import-Module makes New-VirageZip available to Get-Help in that session.
This command displays help without creating a ZIP.
#>

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Version.ps1')

<#
.SYNOPSIS
Reads the built version and checks the architecture of the Windows executables.
#>
function Get-ViragePackageInfo([string]$Distribution,[string]$ExpectedVersion) {
    $exe=Join-Path $Distribution 'virage-print.exe'
    $reported=(& $exe --version) -join "`n"
    if($LASTEXITCODE -ne 0 -or $reported -cnotmatch '^VirageRIP(?: Light)? ([^\s;]+)(?:;|\s|$)'){
        throw 'Cannot read the version of virage-print.exe.'
    }
    $version=Get-VirageBuildVersion -Version $Matches[1]
    if($ExpectedVersion -and $version -cne $ExpectedVersion){
        throw "The requested version $ExpectedVersion differs from the built runtime $version."
    }
    $executables=@('virage-print.exe','virage-submit.exe','virage-curves.exe',
        'virage-options.exe','virage-unprint.exe','testpattern.exe','escputil.exe','VirageRIP.exe')
    $architecture=$null
    foreach($name in $executables){
        $stream=[IO.File]::OpenRead((Join-Path $Distribution $name))
        $reader=[IO.BinaryReader]::new($stream)
        try{
            if($stream.Length -lt 64 -or $reader.ReadUInt16() -ne 0x5a4d){throw "Invalid Windows executable: $name"}
            $stream.Position=60
            $offset=$reader.ReadUInt32()
            if($offset -gt $stream.Length-6){throw "Invalid PE header offset: $name"}
            $stream.Position=$offset
            if($reader.ReadUInt32() -ne 0x4550){throw "Invalid PE signature: $name"}
            $machine=$reader.ReadUInt16()
            $target=switch($machine){ 0x8664 {'x64'} 0xAA64 {'arm64'} default {throw "Unsupported machine type in $name"} }
            if($architecture -and $target -ne $architecture){throw "Mixed architectures in distribution: $name"}
            $architecture=$target
        }finally{$reader.Dispose()}
    }
    return [pscustomobject]@{
        Version=$version;NumericVersion=(Get-VirageNumericVersion $version)
        Architecture=$architecture;Executables=$executables
    }
}

<#
.SYNOPSIS
Validates the runtime catalog and returns the files for the Windows package.
#>
function Get-VirageRuntimeFiles([string]$Distribution,$Info) {
    $catalog=Get-Content -LiteralPath (Join-Path $Distribution 'Gui/Locales/catalog.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $languages=@($catalog.languages | ForEach-Object code)
    if($catalog.default -cne 'en-US' -or ($languages | Sort-Object -Unique).Count -ne 27){throw 'Unexpected GUI language catalog'}
    $messages=(Get-Content -LiteralPath (Join-Path $Distribution 'Gui/Locales/messages.json') -Raw -Encoding UTF8 | ConvertFrom-Json).messages
    $definitions=[Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
    foreach($message in $messages){$definitions.Add($message.id,$message.english)}
    foreach($code in $languages){
        $locale=Get-Content -LiteralPath (Join-Path $Distribution "Gui/Locales/$code.json") -Raw -Encoding UTF8 | ConvertFrom-Json
        $keys=@($locale.strings.PSObject.Properties)
        if($locale.locale -cne $code -or $keys.Count -ne $definitions.Count){throw "Incomplete localization: $code"}
        foreach($key in $keys){
            $value=$key.Value
            if(!$definitions.ContainsKey($key.Name) -or $value -isnot [string] -or [string]::IsNullOrWhiteSpace($value) -or
                $value.Contains([string][char]0xfffd) -or $value -cmatch '\?{3,}|VRGTOKEN|ZXQ'){throw "Invalid resource $code / $($key.Name)"}
            $source=$definitions[$key.Name]
            $format='\{[^{}]+\}'
            if(([regex]::Matches($source,$format).Value -join ',') -cne ([regex]::Matches($value,$format).Value -join ',')){
                throw "Format placeholders differ in $code / $($key.Name)"
            }
            foreach($token in [regex]::Matches($source,'\*\.[a-z0-9;.*]+|virage-print\.exe|VirageRIP\.exe|Build-Windows\.ps1|USBPRINT|\.quad|\.tcp|\.tiragecurves')){
                if(!$value.Contains($token.Value)){throw "Missing technical identifier in $code / $($key.Name)"}
            }
            if($source.EndsWith(' ') -and !$value.EndsWith(' ')){throw "Missing dynamic suffix separator in $code / $($key.Name)"}
        }
    }

    $paths=@($Info.Executables)+@('AUTHORS','LICENSE','LICENSE_WINDOWS.txt','README_WINDOWS_EN.txt',
        'README_WINDOWS_RU.txt','GUI_README_EN.txt','GUI_README_RU.txt','TESTPATTERN_RU.txt')
    $gui=@('Start-VirageRIP.ps1','Virage.Gui.Core.psm1','Virage.Gui.PrnPreview.psm1','Virage.Gui.Pdf.psm1','Virage.Gui.Forms.ps1','Virage.Gui.Preview.ps1',
        'Virage.Gui.Localization.psm1','Virage.Gui.Splash.ps1','Virage.Gui.Theme.ps1','Virage.Gui.Tools.ps1',
        'english.json','Assets/VirageRIP-logo-v2.png','Assets/VirageRIP-logo-v2.png.license','Assets/VirageRIP-icon-v2.png','Assets/VirageRIP-icon-v2.png.license',
        'Assets/VirageRIP-winter.jpg','Assets/VirageRIP-winter.jpg.license','Locales/catalog.json','Locales/messages.json')
    $paths+=@($gui | ForEach-Object { "Gui/$_" })
    $paths+=@($languages | ForEach-Object { "Gui/Locales/$_.json" })
    $paths+=@('01-gray-patch','02-gray-gradients','03-rgb-separation-10','04-linearization-21',
        '05-tonal-test','06-custom-test-page','07-p600-raw8' | ForEach-Object { "patterns/$_.tp" })
    foreach($folder in 'xml','licenses'){
        $directory=Join-Path $Distribution $folder
        if(!(Test-Path -LiteralPath $directory -PathType Container)){throw "Missing runtime directory: $directory"}
        $paths+=@(Get-ChildItem -LiteralPath $directory -Recurse -File | Where-Object {
            if($folder -eq 'xml'){$_.Extension -eq '.xml'}else{$_.Extension -in @('.txt','.md','.json')}
        } | ForEach-Object { $_.FullName.Substring($Distribution.Length+1).Replace('\','/') })
    }
    foreach($name in 'gray-ramp-8.tif','gray-ramp-16.tif','gray-ramp.pgm'){
        if(Test-Path -LiteralPath (Join-Path $Distribution "samples/$name") -PathType Leaf){$paths+="samples/$name"}
    }
    foreach($name in $paths){
        $path=Get-ViragePackageFile $Distribution $name
        if($name -match '^Gui/.*\.ps(m)?1$'){
            $bytes=[IO.File]::ReadAllBytes($path)
            if($bytes.Length -lt 3 -or $bytes[0] -ne 239 -or $bytes[1] -ne 187 -or $bytes[2] -ne 191){
                throw "PowerShell GUI script must use a UTF-8 BOM: $name"
            }
        }
    }
    return @($paths | Sort-Object -Unique)
}

function Get-ViragePackageFile([string]$Root,[string]$Relative) {
    $path=Join-Path $Root $Relative
    $item=Get-Item -LiteralPath $path
    $parent=$item
    while($parent -and $parent.FullName -ne $Root){
        if($parent.Attributes -band [IO.FileAttributes]::ReparsePoint){throw "Linked package file: $Relative"}
        $parent=if($parent -is [IO.FileInfo]){$parent.Directory}else{$parent.Parent}
    }
    if(!$parent -or $item -isnot [IO.FileInfo]){throw "Not a regular package file: $Relative"}
    return $item.FullName
}

<#
.SYNOPSIS
Returns the source files selected by the source package manifest.
#>
function Get-VirageSourceFiles([string]$Project) {
    $manifestPath=Join-Path $Project 'Core/packaging/windows/source-package-files.json'
    $manifest=Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $selected=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach($name in $manifest.root_files){[void]$selected.Add($name)}
    $pending=[Collections.Generic.Stack[string]]::new()
    foreach($name in $manifest.directories){$pending.Push($name)}
    while($pending.Count){
        $relative=$pending.Pop()
        foreach($item in Get-ChildItem -LiteralPath (Join-Path $Project $relative) -Force){
            $name="$relative/$($item.Name)"
            if($item.PSIsContainer){
                if($item.Name -in $manifest.exclude_directories){continue}
                if($item.Attributes -band [IO.FileAttributes]::ReparsePoint){throw "Linked source directory: $name"}
                $pending.Push($name)
            }elseif($item.Name -notin $manifest.exclude_names -and $item.Extension -notin $manifest.exclude_suffixes){
                [void]$selected.Add($name)
            }
        }
    }
    foreach($name in $manifest.required_files){
        if(!$selected.Contains($name)){throw "Required source is excluded: $name"}
    }
    foreach($name in $selected){[void](Get-ViragePackageFile $Project $name)}
    return @($selected | Sort-Object)
}

<#
.SYNOPSIS
Calculates SHA-256 checksums for the selected package files.
#>
function Get-VirageChecksums([string]$Root,[string[]]$Paths) {
    $hashes=[ordered]@{}
    foreach($name in $Paths){
        $path=Get-ViragePackageFile $Root $name
        $hashes[$name]=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()
    }
    return $hashes
}

<#
.SYNOPSIS
Formats a checksum map for SHA256SUMS.txt.
#>
function Format-VirageChecksums($Checksums) {
    $lines=foreach($key in $Checksums.Keys){'{0}  {1}' -f $Checksums[$key],$key}
    return ($lines -join "`n")+"`n"
}

function Get-ViragePackageMetadata([string]$Directory,$Info,$Checksums,[string]$Kind) {
    $metadata=[ordered]@{product='VirageRIP Light';version=$Info.Version;kind=$Kind;files=$Checksums.Count}
    if($Kind -ne 'source'){
        $metadata.architecture='Windows '+$Info.Architecture
        $metadata.runtime_files=$Checksums.Count
        $metadata.gui_default_language='en-US'
        $metadata.gui_languages=@((Get-Content -LiteralPath (Join-Path $Directory 'Gui/Locales/catalog.json') -Raw -Encoding UTF8 |
            ConvertFrom-Json).languages | ForEach-Object code)
    }else{
        $metadata.source_files=$Checksums.Count
        $metadata.selection_manifest='Core/packaging/windows/source-package-files.json'
        $metadata.excluded_root_directories=@('.venv','dist','packages')
    }
    $metadata.created_utc=[DateTimeOffset]::UtcNow.ToString('o')
    return ($metadata | ConvertTo-Json -Depth 4)+"`n"
}

<#
.SYNOPSIS
Writes PACKAGE_INFO.json and SHA256SUMS.txt to a staging directory.
#>
function Write-ViragePackageMetadata([string]$Directory,$Info,$Checksums,[string]$Kind) {
    $encoding=[Text.UTF8Encoding]::new($false)
    [IO.File]::WriteAllText((Join-Path $Directory 'PACKAGE_INFO.json'),(Get-ViragePackageMetadata $Directory $Info $Checksums $Kind),$encoding)
    [IO.File]::WriteAllText((Join-Path $Directory 'SHA256SUMS.txt'),(Format-VirageChecksums $Checksums),$encoding)
}

<#
.SYNOPSIS
Stages package files and verifies their SHA-256 checksums after copying.
#>
function Copy-ViragePackageFiles([string]$Source,[string]$Destination,$Checksums) {
    foreach($name in $Checksums.Keys){
        $target=Join-Path $Destination $name
        [void][IO.Directory]::CreateDirectory((Split-Path $target -Parent))
        [IO.File]::Copy((Get-ViragePackageFile $Source $name),$target)
        if((Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash -ine $Checksums[$name]){throw "Staged file hash mismatch: $name"}
    }
}

<#
.SYNOPSIS
Writes a .sha256 sidecar for a finished package and returns its hash.
#>
function Write-VirageFileHash([string]$Path) {
    $hash=(Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
    [IO.File]::WriteAllText(($Path+'.sha256'),($hash+'  '+[IO.Path]::GetFileName($Path)+"`n"),[Text.Encoding]::ASCII)
    return $hash
}

<#
.SYNOPSIS
Creates and verifies a ZIP archive from a selected set of package files.

.DESCRIPTION
Used by Package-Windows.ps1 to prepare the program ZIP and the source ZIP.
Includes a SHA256SUMS.txt for the contents and writes a .sha256 file for
the finished archive. Run Package-Windows.ps1 -Package for normal use.
#>
function New-VirageZip([string]$Root,[string]$TopLevel,[string]$Destination,$Checksums,$Info,[string]$Kind) {
    Add-Type -AssemblyName System.IO.Compression,System.IO.Compression.FileSystem
    $temp=$Destination+'.'+[guid]::NewGuid().ToString('N')+'.partial'
    try {
        $zip=[IO.Compression.ZipFile]::Open($temp,'Create')
        try {
            foreach($name in $Checksums.Keys){
                [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip,(Get-ViragePackageFile $Root $name),"$TopLevel/$name",'Optimal')
            }
            $metadataName=if($Kind -eq 'source'){'SOURCE_PACKAGE_INFO.json'}else{'PACKAGE_INFO.json'}
            $generated=[ordered]@{'SHA256SUMS.txt'=(Format-VirageChecksums $Checksums)}
            $generated[$metadataName]=Get-ViragePackageMetadata $Root $Info $Checksums $Kind
            foreach($name in $generated.Keys){
                $entry=$zip.CreateEntry("$TopLevel/$name")
                $writer=[IO.StreamWriter]::new($entry.Open(),[Text.UTF8Encoding]::new($false))
                try{$writer.Write($generated[$name])}finally{$writer.Dispose()}
            }
        }finally{$zip.Dispose()}
        $zip=[IO.Compression.ZipFile]::OpenRead($temp)
        try {
            if($zip.Entries.Count -ne $Checksums.Count+2){throw 'Archive entry count mismatch.'}
            foreach($name in $Checksums.Keys){
                $entry=$zip.GetEntry("$TopLevel/$name")
                if(!$entry){throw "Missing archive entry: $name"}
                $stream=$entry.Open()
                try {
                    if((Get-FileHash -InputStream $stream -Algorithm SHA256).Hash -ine $Checksums[$name]){throw "Archive hash mismatch: $name"}
                }finally{$stream.Dispose()}
            }
        }finally{$zip.Dispose()}
        if(Test-Path -LiteralPath $Destination){[IO.File]::Replace($temp,$Destination,[NullString]::Value)}
        else{[IO.File]::Move($temp,$Destination)}
        return Write-VirageFileHash $Destination
    }finally{
        if(Test-Path -LiteralPath $temp){Remove-Item -LiteralPath $temp}
    }
}

Export-ModuleMember -Function @(
    'Get-VirageBuildVersion',
    'Get-ViragePackageInfo',
    'Get-VirageRuntimeFiles',
    'Get-VirageSourceFiles',
    'Get-VirageChecksums',
    'Format-VirageChecksums',
    'Write-ViragePackageMetadata',
    'Copy-ViragePackageFiles',
    'Write-VirageFileHash',
    'New-VirageZip'
)
