#Requires -Version 5.1
# Archived phase acceptance script.
# Offline OCR of completed captures. Windows PowerShell provides WinRT projection.
param([Parameter(Mandatory)][string]$Folder, [Parameter(Mandatory)][string]$ExpectedText)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Runtime.WindowsRuntime
$null = [Windows.Media.Ocr.OcrEngine,Windows.Foundation,ContentType=WindowsRuntime]
$null = [Windows.Globalization.Language,Windows.Globalization,ContentType=WindowsRuntime]
$null = [Windows.Graphics.Imaging.BitmapDecoder,Windows.Graphics.Imaging,ContentType=WindowsRuntime]
$null = [Windows.Storage.StorageFile,Windows.Storage,ContentType=WindowsRuntime]
$null = [Windows.Storage.Streams.IRandomAccessStream,Windows.Storage.Streams,ContentType=WindowsRuntime]
$task = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
    $_.Name -eq 'AsTask' -and $_.IsGenericMethod -and $_.GetParameters().Count -eq 1 -and
    $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation' + [char]96 + '1'
} | Select-Object -First 1
function Await-Result($op,[type]$type) {
    $pending = $task.MakeGenericMethod($type).Invoke($null,@($op))
    $pending.Wait()
    $pending.Result
}
$language = [Windows.Media.Ocr.OcrEngine]::AvailableRecognizerLanguages | Where-Object {
    $_.LanguageTag -match '^zh(-Hans|-CN|$)'
} | Select-Object -First 1
if (!$language) {throw 'Chinese Windows OCR language is unavailable'}
$engine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromLanguage($language)
if (!$engine) {throw 'Chinese Windows OCR could not be opened'}
$hits = 0
foreach ($frame in Get-ChildItem -LiteralPath $Folder -File -Filter 'frame-*.jpg' | Sort-Object Name) {
    $file = Await-Result ([Windows.Storage.StorageFile]::GetFileFromPathAsync($frame.FullName)) ([Windows.Storage.StorageFile])
    $stream = Await-Result ($file.OpenAsync([Windows.Storage.FileAccessMode]::Read)) ([Windows.Storage.Streams.IRandomAccessStream])
    try {
        $decoder = Await-Result ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($stream)) ([Windows.Graphics.Imaging.BitmapDecoder])
        $bitmap = Await-Result ($decoder.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap])
        try {
            $result = Await-Result ($engine.RecognizeAsync($bitmap)) ([Windows.Media.Ocr.OcrResult])
            foreach ($line in $result.Lines) {
                if (($line.Text -replace '\s','').Contains($ExpectedText)) {
                    Write-Output $frame.Name
                    $hits++
                    break
                }
            }
        } finally { $bitmap.Dispose() }
    } finally { $stream.Dispose() }
    if ($hits -ge 2) { break }
}
