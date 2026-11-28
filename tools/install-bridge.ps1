param(
    [Parameter(Mandatory)][string]$Root,
    [Parameter(Mandatory)][string]$UE4SS,
    [Parameter(Mandatory)][string]$NativeDll,
    [switch]$Probe,
    [switch]$Phase3Probe,
    [switch]$AllowWrite
)
$ErrorActionPreference = 'Stop'
$win64 = Join-Path (Resolve-Path -LiteralPath $Root).ProviderPath 'DSGame/Binaries/Win64'
$game = Join-Path $win64 'DSGame-Win64-Shipping.exe'
if (!(Test-Path -LiteralPath $game -PathType Leaf)) { throw 'ALIGNMENT Shipping executable not found.' }
if (Get-Process DSGame-Win64-Shipping -ErrorAction SilentlyContinue | Where-Object Path -eq $game) {
    throw 'Close the selected game instance before installing.'
}
$repo = Split-Path $PSScriptRoot -Parent
$contracts = Get-Content -LiteralPath (Join-Path $repo 'src/bridge/build-contracts.json') -Raw | ConvertFrom-Json -AsHashtable
$checksum = (Get-FileHash -LiteralPath $game -Algorithm SHA256).Hash.ToLowerInvariant()
if (!$contracts.Contains($checksum)) { Write-Output "Unknown executable $checksum. Bridge will operate read-only." }
if ($Phase3Probe -and ($Probe -or $checksum -ne '7ead11e2085c690d2c08554a4160d4857c1eb9d7cc866b7bc2a436a44b042f6d')) {
    throw 'The Phase 3 probe requires its tested executable and a separate probe session.'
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
    if ($Phase3Probe -and !(Test-Path -LiteralPath (Join-Path $hostDir 'Mods/Phase3Probe/scripts/main.lua') -PathType Leaf)) {
        throw 'The current installation has no Phase 3 probe. Uninstall it before starting a probe session.'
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
    $settings = Join-Path $stageHost 'UE4SS-settings.ini'
    $ini = [IO.File]::ReadAllText($settings) -replace '(?m)^(GuiConsoleEnabled|ConsoleEnabled)\s*=\s*1\b', '$1 = 0'
    [IO.File]::WriteAllText($settings, $ini)
    $stageMods = Join-Path $stageHost 'Mods'
    $mod = Join-Path $stageMods 'AlignmentBridge'
    $scripts = Join-Path $mod 'scripts'
    $null = New-Item -ItemType Directory -Path $scripts
    $null = New-Item -ItemType Directory -Path (Join-Path $mod 'screenshots')
    Copy-Item -LiteralPath $dll -Destination (Join-Path $mod 'alignment_native.dll')
    $config = Get-Content -LiteralPath (Join-Path $repo 'src/bridge/config.json') -Raw | ConvertFrom-Json
    $config.allow_write = [bool]$AllowWrite
    $config | ConvertTo-Json | Set-Content -Encoding utf8NoBOM -LiteralPath (Join-Path $mod 'config.json')
    Get-ChildItem -LiteralPath (Join-Path $repo 'src/bridge/lua') -File -Filter '*.lua' | Copy-Item -Destination $scripts
    Set-Content -LiteralPath (Join-Path $stageMods 'mods.txt') -Encoding ascii -Value 'AlignmentBridge : 1'
    if ($Phase3Probe) {
        Copy-Item -LiteralPath (Join-Path $repo 'probe/lua/Phase3Probe') -Destination $stageMods -Recurse
        Add-Content -LiteralPath (Join-Path $stageMods 'mods.txt') -Encoding ascii -Value 'Phase3Probe : 1'
    }
    if ($Probe) {
        $probeDir = Join-Path $repo 'probe/lua/Phase2Probe'
        Copy-Item -LiteralPath $probeDir -Destination $stageMods -Recurse
        Add-Content -LiteralPath (Join-Path $stageMods 'mods.txt') -Encoding ascii -Value 'Phase2Probe : 1'
        $dumpDir = [IO.Directory]::CreateDirectory((Join-Path $repo 'probe/dumps/7ead11e2')).FullName
        $ini = $ini -replace '(?m)^OutputPath\s*=[^\r\n]*', "OutputPath = $dumpDir"
        [IO.File]::WriteAllText($settings, $ini)
    }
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
