param(
    [Parameter(Mandatory)][string]$Root,
    [Parameter(Mandatory)][string]$Manifest,
    [ValidateSet('Clean','Installed')][string]$State = 'Clean'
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
$changed = $added = $unexpected = 0
$modRoot = 'DSGame\Binaries\Win64\ue4ss\'
Get-ChildItem -LiteralPath $rootPath -Recurse -File -Force | ForEach-Object {
    $name = [IO.Path]::GetRelativePath($rootPath, $_.FullName)
    if (!$entries.ContainsKey($name)) {
        Write-Output "ADDED $name"
        $added++
        if ($State -eq 'Clean' -or !($name.StartsWith($modRoot, [StringComparison]::OrdinalIgnoreCase) -or
              $name -eq 'DSGame\Binaries\Win64\dwmapi.dll')) { $unexpected++ }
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
if ($State -eq 'Installed') {
    foreach ($required in @('dwmapi.dll','ue4ss/.alignment-bridge-owned','ue4ss/Mods/AlignmentBridge/alignment_native.dll')) {
        if (!(Test-Path -LiteralPath (Join-Path $rootPath "DSGame/Binaries/Win64/$required") -PathType Leaf)) {
            Write-Output "Missing bridge file $required"
            $unexpected++
        }
    }
}
if ($changed -or $missing -or $unexpected) { exit 1 }
exit 0

