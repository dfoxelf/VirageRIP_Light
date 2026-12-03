# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
#requires -Version 5.1
param([Parameter(Mandatory=$true)][string]$OutputPath,
      [string]$InputPath=(Join-Path $PSScriptRoot 'Assets/VirageRIP-icon-v2.png'))
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Drawing
$sourceImage=[Drawing.Image]::FromFile([IO.Path]::GetFullPath($InputPath))
try{
$frames=@(foreach($size in @(16,24,32,48,64,128,256)){
    $bitmap=New-Object Drawing.Bitmap($size,$size)
    $graphics=[Drawing.Graphics]::FromImage($bitmap)
    try{
        $graphics.Clear([Drawing.Color]::Transparent)
        $graphics.InterpolationMode=[Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $graphics.DrawImage($sourceImage,0,0,$size,$size)
        $memory=New-Object IO.MemoryStream
        try{$bitmap.Save($memory,[Drawing.Imaging.ImageFormat]::Png);[pscustomobject]@{Size=$size;Bytes=$memory.ToArray()}}finally{$memory.Dispose()}
    }finally{$graphics.Dispose();$bitmap.Dispose()}
})
}finally{$sourceImage.Dispose()}
$stream=[IO.File]::Create([IO.Path]::GetFullPath($OutputPath));$writer=New-Object IO.BinaryWriter($stream)
try{
    $writer.Write([uint16]0);$writer.Write([uint16]1);$writer.Write([uint16]$frames.Count)
    $offset=6+16*$frames.Count
    foreach($frame in $frames){
        $writer.Write([byte]($frame.Size%256));$writer.Write([byte]($frame.Size%256));$writer.Write([uint16]0)
        $writer.Write([uint16]1);$writer.Write([uint16]32);$writer.Write([uint32]$frame.Bytes.Length);$writer.Write([uint32]$offset)
        $offset+=$frame.Bytes.Length
    }
    foreach($frame in $frames){$writer.Write([byte[]]$frame.Bytes)}
}finally{$writer.Dispose();$stream.Dispose()}
