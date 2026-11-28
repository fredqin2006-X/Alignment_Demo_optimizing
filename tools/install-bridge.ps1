param(
    [Parameter(Mandatory)][string]$Root,
    [Parameter(Mandatory)][string]$UE4SS,
    [Parameter(Mandatory)][string]$NativeDll
)
$ErrorActionPreference = 'Stop'
$win64 = Join-Path (Resolve-Path -LiteralPath $Root).ProviderPath 'DSGame/Binaries/Win64'
$game = Join-Path $win64 'DSGame-Win64-Shipping.exe'
if (!(Test-Path -LiteralPath $game -PathType Leaf)) { throw 'ALIGNMENT Shipping executable not found.' }
if (Get-Process DSGame-Win64-Shipping -ErrorAction SilentlyContinue | Where-Object Path -eq $game) {
    throw 'Close the selected game instance before installing.'
}
if ((Get-Item -LiteralPath $game).VersionInfo.FileVersion -notmatch 'CL-58902052$') {
    throw 'This bridge package is pinned to the verified 5.8.4-58902052 build.'
}
$verifiedHash = '88F4B97770FDDA3AA11859EB2D37FA1B301C2902A153ED147DAE527C3B797402'
if ((Get-FileHash -LiteralPath $game -Algorithm SHA256).Hash -ne $verifiedHash) {
    throw 'Shipping executable SHA-256 differs from the verified build. Use the pinned acceptance copy.'
}

$loader = Join-Path $win64 'dwmapi.dll'
$hostDir = Join-Path $win64 'ue4ss'
$marker = Join-Path $hostDir '.alignment-bridge-owned'
if (Test-Path -LiteralPath $marker -PathType Leaf) {
    if ((Get-Content -Raw -LiteralPath $marker).Trim() -ne 'AlignmentBridge 0.1.0') { throw 'Unknown install marker.' }
    if (!(Test-Path -LiteralPath $loader -PathType Leaf) -or
        !(Test-Path -LiteralPath (Join-Path $hostDir 'Mods/AlignmentBridge/alignment_native.dll') -PathType Leaf)) {
        throw 'Incomplete install. Uninstall the existing package first.'
    }
    Write-Output 'AlignmentBridge already installed.'
    exit 0
}
if ((Test-Path -LiteralPath $loader) -or (Test-Path -LiteralPath $hostDir)) { throw 'Existing UE4SS files would be overwritten.' }
$source = (Resolve-Path -LiteralPath $UE4SS).ProviderPath
$dll = (Resolve-Path -LiteralPath $NativeDll).ProviderPath
if (!(Test-Path -LiteralPath (Join-Path $source 'dwmapi.dll') -PathType Leaf) -or
    !(Test-Path -LiteralPath (Join-Path $source 'ue4ss/UE4SS.dll') -PathType Leaf)) {
    throw 'Expected the extracted UE4SS v4.0.0 release directory.'
}
$repo = Split-Path $PSScriptRoot -Parent
$staging = Join-Path $win64 ('.alignment-bridge-stage-' + [guid]::NewGuid().ToString('N'))
if ((Split-Path -Parent ([IO.Path]::GetFullPath($staging))) -ne (Resolve-Path -LiteralPath $win64).ProviderPath) {
    throw 'Unexpected staging path.'
}
$null = New-Item -ItemType Directory -Path $staging
$hostPublished = $false
$loaderPublished = $false
try {
    Copy-Item -LiteralPath (Join-Path $source 'ue4ss') -Destination $staging -Recurse
    $stageHost = Join-Path $staging 'ue4ss'
    $stageMods = Join-Path $stageHost 'Mods'
    $mod = Join-Path $stageMods 'AlignmentBridge'
    $scripts = Join-Path $mod 'scripts'
    $null = New-Item -ItemType Directory -Path $scripts
    $null = New-Item -ItemType Directory -Path (Join-Path $mod 'screenshots')
    Copy-Item -LiteralPath $dll -Destination (Join-Path $mod 'alignment_native.dll')
    Copy-Item -LiteralPath (Join-Path $repo 'src/bridge/config.json'), (Join-Path $repo 'standards/cn-road-standards.json') -Destination $mod
    Copy-Item -LiteralPath (Join-Path $repo 'src/bridge/lua/main.lua'), (Join-Path $repo 'src/bridge/lua/json.lua'), (Join-Path $repo 'src/bridge/lua/road_edit.lua') -Destination $scripts
    Set-Content -LiteralPath (Join-Path $stageMods 'mods.txt') -Encoding ascii -Value 'AlignmentBridge : 1'
    Set-Content -LiteralPath (Join-Path $stageHost '.alignment-bridge-owned') -Encoding ascii -Value 'AlignmentBridge 0.1.0'
    Copy-Item -LiteralPath (Join-Path $source 'dwmapi.dll') -Destination $staging
    Move-Item -LiteralPath $stageHost -Destination $hostDir
    $hostPublished = $true
    Move-Item -LiteralPath (Join-Path $staging 'dwmapi.dll') -Destination $loader
    $loaderPublished = $true
} catch {
    if ($loaderPublished) { Remove-Item -LiteralPath $loader -Force }
    if ($hostPublished) {
        $resolvedHost = (Resolve-Path -LiteralPath $hostDir).ProviderPath
        if ($resolvedHost -eq (Join-Path (Resolve-Path -LiteralPath $win64).ProviderPath 'ue4ss')) {
            Remove-Item -LiteralPath $resolvedHost -Force -Recurse
        }
    }
    throw
} finally {
    if (Test-Path -LiteralPath $staging) {
        $resolvedStage = (Resolve-Path -LiteralPath $staging).ProviderPath
        if ((Split-Path -Parent $resolvedStage) -eq (Resolve-Path -LiteralPath $win64).ProviderPath -and
            (Split-Path -Leaf $resolvedStage) -like '.alignment-bridge-stage-*') {
            Remove-Item -LiteralPath $resolvedStage -Force -Recurse
        }
    }
}
Write-Output "Installed AlignmentBridge in $win64"
