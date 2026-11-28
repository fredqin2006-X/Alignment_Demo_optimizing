#Requires -Version 7.0
<#
.SYNOPSIS
Build and record a release from a clean checkout, or check a manifest against existing outputs.
#>
param(
    [switch]$Check,
    [switch]$Offline,
    [ValidateRange(1, 128)][int]$Jobs = [Math]::Min([Environment]::ProcessorCount, 8)
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'bridge-installation.ps1')
. (Join-Path $PSScriptRoot 'dependencies.ps1')

function Get-CleanSourceCommit([string]$Repo) {
    $commit = git -C $Repo rev-parse --verify HEAD
    if ($LASTEXITCODE -or $commit -notmatch '^[0-9a-f]{40,64}$') { throw 'Cannot identify the source commit.' }
    $top = git -C $Repo rev-parse --show-toplevel
    if ($LASTEXITCODE -or [IO.Path]::GetFullPath($top) -ne $Repo) { throw 'Expected the Git checkout root.' }
    $changes = @(git -C $Repo status --porcelain=v1 --untracked-files=all)
    if ($LASTEXITCODE -or $changes.Count) {
        throw ('Release generation requires a clean, committed checkout.' + [Environment]::NewLine +
            ($changes -join [Environment]::NewLine))
    }
    $null = git -C $Repo ls-files --error-unmatch -- VERSION
    if ($LASTEXITCODE) { throw 'Release generation requires VERSION to be tracked.' }
    return $commit
}

$repo = Split-Path $PSScriptRoot -Parent
$sourceCommit = Get-CleanSourceCommit $repo
$version = Get-ProductVersion $repo
$out = Join-Path $repo "build/release/$version/manifest.json"
Assert-PlainPath $out
if (!$Check) { & (Join-Path $PSScriptRoot 'dev-env.ps1') -CleanBuild -Offline:$Offline -Jobs $Jobs }

$dll = Join-Path $repo 'build/bridge/alignment_native.dll'
$dist = Join-Path $repo 'src/mcp-server/dist'
$contracts = Join-Path $repo 'src/bridge/build-contracts.json'
$archivePin = Get-UE4SSDependency
$downloads = Join-Path $repo 'build/downloads'
$ue4ss = Join-Path $downloads 'ue4ss'
Assert-PlainPath (Join-Path $downloads $archivePin.archive)
Assert-PinnedUE4SS (Join-Path $downloads $archivePin.archive) $ue4ss $archivePin.sha256

$artifactFiles = @($dll, $contracts, (Join-Path $repo 'src/bridge/config.json'),
    (Join-Path $repo 'src/mcp-server/package.json'), (Join-Path $repo 'src/mcp-server/package-lock.json'))
$files = @(
    foreach ($path in $artifactFiles) {
        Assert-PlainPath $path
        Get-FileRecord $repo (Get-Item -LiteralPath $path)
    }
    Get-TreeRecords $repo (Join-Path $repo 'src/bridge/lua')
    Get-TreeRecords $repo $dist
)
$artifacts = [Collections.Generic.SortedDictionary[string, object]]::new([StringComparer]::Ordinal)
foreach ($file in $files) { $artifacts.Add($file.path, $file) }
if (!$artifacts.ContainsKey('src/mcp-server/dist/index.js')) { throw 'Missing MCP server entry point in dist.' }

$installedFiles = [ordered]@{}
foreach ($mode in @('read_only', 'write')) {
    $stage = New-PrivateStage $repo
    try {
        Stage-BridgePayload $stage $repo $ue4ss $dll ($mode -eq 'write') 'none'
        $installedFiles[$mode] = @(Get-TreeRecords $stage)
    } finally { Remove-PrivateStage $stage $repo }
}
if ((Get-CleanSourceCommit $repo) -ne $sourceCommit) { throw 'Source commit changed during release generation.' }
$manifest = [ordered]@{
    format = 1
    product = 'AlignmentBridge'
    version = $version
    source_commit = $sourceCommit
    build_contract_sha256 = Get-Sha256 $contracts
    dependencies = [ordered]@{ue4ss = $archivePin; node = [ordered]@{requirement = Get-NodeRequirement $repo}}
    artifacts = @($artifacts.Values)
    installed_files = $installedFiles
}
$json = ($manifest | ConvertTo-Json -Depth 16) + [char]10
if ($Check) {
    $expectedHash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($json)))
    if ((Get-Sha256 $out) -ne $expectedHash) { throw "Artifacts or source differ from release manifest: $out" }
    Write-Output "Verified $out SHA-256 $(Get-Sha256 $out) source $sourceCommit"
    return
}
$null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($out))
$temp = "$out.$([guid]::NewGuid().ToString('N')).tmp"
[IO.File]::WriteAllText($temp, $json)
try { [IO.File]::Move($temp, $out, $true) }
finally { if (Test-Path -LiteralPath $temp -PathType Leaf) { [IO.File]::Delete($temp) } }
Write-Output "Recorded $out SHA-256 $(Get-Sha256 $out) source $sourceCommit"
