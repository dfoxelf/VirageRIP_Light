# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
param([string]$EmitVersion='')

function Get-VirageBuildVersion {
    param([string]$ProjectDirectory,[string]$Version='')
    if(-not $Version){$Version=(Get-Content -LiteralPath (Join-Path $ProjectDirectory 'VERSION') -Raw -Encoding UTF8).Trim()}
    $pattern='\A(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(?:-([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?(?:\+([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?\z'
    $match=[regex]::Match($Version,$pattern)
    if(-not $match.Success -or $Version.Length -gt 100){throw 'Invalid version. Use e.g. 0.1.0-dev5, 1.0.0-rc.1 or 1.0.0.'}
    foreach($index in 1..3){if([decimal]$match.Groups[$index].Value -gt 65535){throw 'Windows version components must be in 0..65535.'}}
    $pre=$match.Groups[4].Value
    foreach($part in ($pre -split '\.')){if($part -match '\A[0-9]+\z' -and $part.Length -gt 1 -and $part.StartsWith('0')){throw 'Numeric prerelease identifiers must not have leading zeroes.'}}
    $revision=[regex]::Match($pre,'([0-9]+)$')
    if($revision.Success -and [decimal]$revision.Value -gt 65535){throw 'Windows version components must be in 0..65535.'}
    return $Version
}

function New-VirageBuildVersion {
    param([string]$ProjectDirectory)
    $path=Join-Path $ProjectDirectory 'VERSION'
    $current=Get-VirageBuildVersion -ProjectDirectory $ProjectDirectory
    if($current -notmatch '\A(\d+)\.(\d+)\.(\d+)\z'){
        throw 'Automatic builds need a numeric major.minor.patch in VERSION.'
    }
    $patch=[int]$Matches[3]+1
    $next=Get-VirageBuildVersion -ProjectDirectory $ProjectDirectory -Version ($Matches[1]+'.'+$Matches[2]+'.'+$patch)
    $temp=Join-Path (Join-Path $ProjectDirectory 'build') 'windows-version.tmp'
    [IO.File]::WriteAllText($temp,($next+[char]10),[Text.Encoding]::ASCII)
    [IO.File]::Replace($temp,$path,[NullString]::Value)
    return $next
}

function Get-VirageNumericVersion([string]$Version) {
    $Version=Get-VirageBuildVersion -Version $Version
    $parts=[regex]::Match($Version,'^([0-9]+\.[0-9]+\.[0-9]+)(?:-([^+]+))?')
    $revision=[regex]::Match($parts.Groups[2].Value,'([0-9]+)$')
    $number=if($revision.Success){[int]$revision.Value}else{0}
    return $parts.Groups[1].Value+'.'+$number
}

if($EmitVersion){Get-VirageNumericVersion -Version $EmitVersion}
