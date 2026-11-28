# Runtime dependency pins shared by dev-env and the release manifest.
function Get-UE4SSDependency {
    return [ordered]@{
        version = '4.0.0'
        archive = 'UE4SS_v4.0.0.zip'
        sha256 = '251ad0d1381a241750e036f5918cbf2b5d7ec58ebc608cb2dd09d459d0c81e45'
        url = 'https://github.com/UE4SS-RE/RE-UE4SS/releases/download/v4.0.0/UE4SS_v4.0.0.zip'
    }
}

function Get-NodeRequirement([string]$Repo) {
    $package = Get-Content -LiteralPath (Join-Path $Repo 'src/mcp-server/package.json') -Raw | ConvertFrom-Json
    if (!$package.engines.node) { throw 'src/mcp-server/package.json is missing engines.node.' }
    return $package.engines.node
}

function Assert-PinnedUE4SS([string]$Archive, [string]$Extracted, [string]$Sha256) {
    if ((Get-Sha256 $Archive) -ne $Sha256) { throw "Cached SHA-256 mismatch: $Archive" }
    $zip = [IO.Compression.ZipFile]::OpenRead($Archive)
    try {
        $files = @(foreach ($entry in $zip.Entries) {
            if (!$entry.Name) { continue }
            $stream = $entry.Open()
            try {
                [ordered]@{path = $entry.FullName; sha256 = (Get-FileHash -InputStream $stream).Hash.ToLowerInvariant()}
            } finally { $stream.Dispose() }
        })
    } finally { $zip.Dispose() }
    $loader = Get-Item -LiteralPath (Join-Path $Extracted 'dwmapi.dll')
    Assert-PlainPath $loader.FullName
    $actual = @((Get-FileRecord $Extracted $loader)) + @(Get-TreeRecords $Extracted (Join-Path $Extracted 'ue4ss'))
    $differences = @(Compare-FileRecords $files $actual)
    if ($differences.Count) {
        throw ("Extracted UE4SS differs from the pinned archive. Move the cache directory aside and rebuild: $Extracted" +
            [Environment]::NewLine + ($differences -join [Environment]::NewLine))
    }
}
