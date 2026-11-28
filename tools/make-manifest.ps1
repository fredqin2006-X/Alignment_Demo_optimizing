param(
    [Parameter(Mandatory)][string]$Root,
    [Parameter(Mandatory)][string]$Out
)
$ErrorActionPreference = 'Stop'
$rootPath = (Resolve-Path -LiteralPath $Root).ProviderPath
$outPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Out)
$relativeOut = [IO.Path]::GetRelativePath($rootPath, $outPath)
if ($relativeOut -ne '..' -and !$relativeOut.StartsWith('..' + [IO.Path]::DirectorySeparatorChar) -and ![IO.Path]::IsPathRooted($relativeOut)) {
    throw 'The manifest must be outside the scanned directory.'
}
$watch = [Diagnostics.Stopwatch]::StartNew()
$lines = [Collections.Generic.List[string]]::new()
Get-ChildItem -LiteralPath $rootPath -Recurse -File -Force | ForEach-Object {
    $name = [IO.Path]::GetRelativePath($rootPath, $_.FullName)
    $hash = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash
    $lines.Add("$name`t$($_.Length)`t$hash")
}
$lines.Sort([StringComparer]::Ordinal)
$null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($outPath))
[IO.File]::WriteAllLines($outPath, $lines)
Write-Output "FILES $($lines.Count) SECONDS $([Math]::Round($watch.Elapsed.TotalSeconds, 2))"

