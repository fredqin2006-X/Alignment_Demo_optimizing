param(
    [Parameter(Mandatory)][string]$Root,
    [Parameter(Mandatory)][string]$Manifest
)
$ErrorActionPreference = 'Stop'
$rootPath = (Resolve-Path -LiteralPath $Root).ProviderPath
$entries = [Collections.Generic.Dictionary[string, object]]::new([StringComparer]::Ordinal)
foreach ($line in Get-Content -LiteralPath $Manifest -Encoding utf8) {
    $name, $size, $hash = $line -split "`t"
    if ($size -notmatch '^\d+$' -or $hash -notmatch '^[0-9A-Fa-f]{64}$' -or !$name) {
        throw 'Invalid manifest entry.'
    }
    $entries.Add($name, @([long]$size, $hash))
}
if (!$entries.Count) { throw 'Empty manifest.' }
$changed = $added = 0
Get-ChildItem -LiteralPath $rootPath -Recurse -File -Force | ForEach-Object {
    $name = [IO.Path]::GetRelativePath($rootPath, $_.FullName)
    if (!$entries.ContainsKey($name)) {
        Write-Output "ADDED $name"
        $added++
    } else {
        $size, $hash = $entries[$name]
        $null = $entries.Remove($name)
        if ($_.Length -ne $size -or (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash -ne $hash) {
            Write-Output "CHANGED $name"
            $changed++
        }
    }
}
$missing = $entries.Count
$entries.Keys | Sort-Object -CaseSensitive | ForEach-Object { Write-Output "MISSING $_" }
Write-Output "CHANGED $changed MISSING $missing ADDED $added"
if ($changed -or $missing) { exit 1 }
exit 0

