param([string]$Root = (Join-Path $PSScriptRoot '..'))
$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path -LiteralPath $Root).ProviderPath
# Include new documents during development. Ignore generated dependency and build trees.
$documents = & git -C $repo -c core.quotepath=false ls-files --cached --others --exclude-standard -- '*.md'
if ($LASTEXITCODE -ne 0) { throw "Cannot enumerate Markdown in $repo" }
$failures = 0
$checked = 0
foreach ($name in $documents | Sort-Object -Unique) {
    $path = Join-Path $repo $name
    if (!(Test-Path -LiteralPath $path -PathType Leaf)) { continue }
    $lineNumber = 0
    $fence = ''
    foreach ($line in [IO.File]::ReadLines($path)) {
        $lineNumber++
        if ($line -match '^\s*(`{3,}|~{3,})') {
            $marker = $Matches[1]
            if (!$fence) { $fence = $marker }
            elseif ($marker.StartsWith($fence)) { $fence = '' }
            continue
        }
        if ($fence) { continue }
        $content = $line -replace '(`+).*?\1', ''
        $links = [regex]::Matches($content, '\]\(\s*(?:<(?<path>[^>]+)>|(?<path>[^\s)]+))|^\s*\[[^\]]+\]:\s*(?:<(?<path>[^>]+)>|(?<path>\S+))')
        foreach ($link in $links) {
            $href = $link.Groups['path'].Value
            if ($href -match '^(?:[a-z][a-z0-9+.-]*:|//|#)') { continue }
            $relative = [Uri]::UnescapeDataString(($href -split '[?#]', 2)[0])
            if (!$relative) { continue }
            $checked++
            $target = [IO.Path]::Combine([IO.Path]::GetDirectoryName($path), $relative)
            if (!(Test-Path -LiteralPath $target)) {
                Write-Output ("{0}:{1} -> {2}" -f $name, $lineNumber, $href)
                $failures++
            }
        }
    }
}
Write-Output "Checked $checked local paths, $failures broken."
if ($failures) { exit 1 }
exit 0
