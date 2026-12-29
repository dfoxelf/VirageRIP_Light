# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only

<#
.SYNOPSIS
Renders a PDF page through the Windows PDF component.

.DESCRIPTION
The GUI imports this module in a background runspace when opening or printing
a PDF. Windows PowerShell supplies the WinRT bridge, and the print engine
receives a single-page TIFF.

.COMPONENT
VirageRIP GUI
#>

<#
.SYNOPSIS
Waits for a WinRT action or operation with a time limit.

.DESCRIPTION
Converts the WinRT operation to a .NET task and cancels it if it times out.
This function runs on a worker thread.

.PARAMETER Operation
WinRT asynchronous action or operation.

.PARAMETER ResultType
Result type for a WinRT operation that returns a value.

.INPUTS
None.

.OUTPUTS
The result of the operation, if it returns a value.
#>
function Wait-ViragePdfOperation($Operation,[type]$ResultType) {
    if($ResultType){
        $task=$script:pdfAsTask.MakeGenericMethod($ResultType).Invoke($null,@($Operation))
    }else{
        $actionType=[Windows.Foundation.IAsyncAction, Windows.Foundation, ContentType=WindowsRuntime]
        $converter=[System.WindowsRuntimeSystemExtensions].GetMethod('AsTask',[type[]]@($actionType))
        $task=$converter.Invoke($null,@($Operation))
    }
    if([Threading.Tasks.Task]::WaitAny([Threading.Tasks.Task[]]@($task),60000) -lt 0){
        try{$Operation.Cancel()}catch{}
        throw [TimeoutException]::new('Windows PDF rendering timed out.')
    }
    if($ResultType){$task.GetAwaiter().GetResult()}else{[void]$task.GetAwaiter().GetResult()}
}

<#
.SYNOPSIS
Exports one PDF page as a TIFF for preview or printing.

.DESCRIPTION
Returns page count, dimensions and raster size, or an error code with a
diagnostic. Preview rasters are limited to 1024 pixels on the longest side.
Zoomed previews use a separate raster with a bounded pixel count. Print
rasters use up to 720 ppi and are bounded for large PDF pages.

.PARAMETER Path
Path to the PDF document.

.PARAMETER Page
One-based page number.

.PARAMETER Destination
New TIFF path inside the GUI's private working directory.

.PARAMETER Preview
Render at preview size.

.PARAMETER Detail
Render a higher-resolution PNG for the zoomed sheet view.

.INPUTS
None.

.OUTPUTS
System.Management.Automation.PSCustomObject. Raster metadata or error details.
#>
function Export-ViragePdfPage {
    param([string]$Path,[int]$Page,[string]$Destination,[switch]$Preview,[switch]$Detail)
    $ErrorActionPreference='Stop'
    $code='Open'
    $partial=$Destination+'.partial'
    try {
        $fullPath=[IO.Path]::GetFullPath($Path)
        $reader=[IO.BinaryReader]::new([IO.File]::OpenRead($fullPath))
        try{$header=[Text.Encoding]::ASCII.GetString($reader.ReadBytes(1024))}finally{$reader.Dispose()}
        if($header -notmatch '%PDF-[0-9]\.[0-9]'){throw 'The file has no PDF header.'}
        $code='Unavailable'
        Add-Type -AssemblyName System.Runtime.WindowsRuntime
        $pdfType=[Windows.Data.Pdf.PdfDocument, Windows.Data.Pdf, ContentType=WindowsRuntime]
        $fileType=[Windows.Storage.StorageFile, Windows.Storage, ContentType=WindowsRuntime]
        $streamType=[Windows.Storage.Streams.InMemoryRandomAccessStream, Windows.Storage.Streams, ContentType=WindowsRuntime]
        $optionsType=[Windows.Data.Pdf.PdfPageRenderOptions, Windows.Data.Pdf, ContentType=WindowsRuntime]
        $encoderType=[Windows.Graphics.Imaging.BitmapEncoder, Windows.Graphics.Imaging, ContentType=WindowsRuntime]
        $colorsType=[Windows.UI.Colors, Windows.UI, ContentType=WindowsRuntime]
        if(-not $script:pdfAsTask){
            $script:pdfAsTask=[System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
                $_.Name -eq 'AsTask' -and $_.IsGenericMethodDefinition -and
                    $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
            } | Select-Object -First 1
        }
        if(-not $script:pdfAsTask){throw 'Windows Runtime task conversion is unavailable.'}
        $code='Open'
        $file=Wait-ViragePdfOperation ($fileType::GetFileFromPathAsync($fullPath)) $fileType
        $document=Wait-ViragePdfOperation ($pdfType::LoadFromFileAsync($file,'')) $pdfType
        if($document.IsPasswordProtected){$code='Protected';throw 'The PDF is password-protected.'}
        $count=$document.PageCount
        if($Page -lt 1 -or $Page -gt $count){$code='Page';throw "Page $Page is outside the document (page count $count)."}
        $code='Render'
        $pageObject=$document.GetPage([uint32]($Page-1))
        try {
            $size=$pageObject.Size
            $longest=[math]::Max($size.Width,$size.Height)
            $area=[double]$size.Width*$size.Height
            if($area -le 0 -or [double]::IsInfinity($area) -or [double]::IsNaN($area)){throw 'Invalid PDF page dimensions.'}
            if($longest -gt 16384 -or $area -gt 48e6){$code='Size';throw 'The PDF page exceeds the raster size limit.'}
            $scale=if($Preview){[math]::Min(2.0,1024.0/$longest)}elseif($Detail){
                [math]::Min(6144.0/$longest,[math]::Sqrt(12e6/$area))
            }else{
                # The pixel budget allows A4 and Letter at the full print raster density.
                [math]::Min(720/96.0,[math]::Min(16384/$longest,[math]::Sqrt(64e6/$area)))
            }
            $width=[int][math]::Max(1,[math]::Floor($size.Width*$scale))
            $height=[int][math]::Max(1,[math]::Floor($size.Height*$scale))
            $options=$optionsType::new()
            $options.DestinationWidth=[uint32]$width
            $options.DestinationHeight=[uint32]$height
            $options.BackgroundColor=$colorsType::White
            $options.IsIgnoringHighContrast=$true
            $options.BitmapEncoderId=if($Detail){$encoderType::PngEncoderId}else{$encoderType::TiffEncoderId}
            $stream=$streamType::new()
            try {
                Wait-ViragePdfOperation ($pageObject.RenderToStreamAsync($stream,$options))
                $stream.Seek(0)
                $inputStream=[System.IO.WindowsRuntimeStreamExtensions]::AsStreamForRead($stream)
                try {
                    $output=[IO.File]::Open($partial,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write)
                    try {$inputStream.CopyTo($output)} finally {$output.Dispose()}
                }finally{$inputStream.Dispose()}
            }finally{$stream.Dispose()}
        }finally{$pageObject.Dispose()}
        [IO.File]::Move($partial,$Destination)
        [pscustomobject]@{
            Path=$Destination;Page=$Page;Count=[int]$count;Width=$width;Height=$height
            WidthMm=[double]$size.Width*25.4/96;HeightMm=[double]$size.Height*25.4/96
            Ppi=$width*96.0/$size.Width
        }
    }catch{
        $exception=$_.Exception
        while($exception.InnerException){$exception=$exception.InnerException}
        if($exception -is [TimeoutException]){$code='Timeout'}
        elseif($exception.HResult -in @(0x80040154,0x80004001,0x8007007e)){$code='Unavailable'}
        elseif($code -eq 'Open' -and $exception.HResult -eq 0x8007052b){$code='Protected'}
        [pscustomobject]@{Error=$code;Detail=$exception.Message}
    }finally{
        if([IO.File]::Exists($partial)){Remove-Item -LiteralPath $partial -ErrorAction SilentlyContinue}
    }
}
Export-ModuleMember -Function Export-ViragePdfPage
