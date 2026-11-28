#Requires -Version 7.0
param(
    [Parameter(Mandatory)][string]$Root,
    [Parameter(Mandatory)][ValidatePattern('^[a-z0-9][a-z0-9.-]*$')][string]$Run
)

$ErrorActionPreference = 'Stop'
$tools = Split-Path -Parent $PSScriptRoot
$repo = Split-Path -Parent $tools
. (Join-Path $tools 'bridge-installation.ps1')
$win64 = Get-GameWin64 $Root
$lock = Enter-InstallLock $win64
try {
    Assert-GameClosed $win64
    $ownership = Read-Ownership $win64
    if (!$ownership) { throw 'The test installation manifest is required.' }
    $archive = Join-Path $repo "build/runtime-archives/$Run"
    Assert-PlainPath $archive
    if (Get-PathItem $archive) { throw "Runtime evidence already exists: $archive" }
    $paths = @('ue4ss/UE4SS.log', 'ue4ss/Mods/AlignmentBridge/bridge.log', 'ue4ss/Mods/AlignmentBridge/bridge.log.1')
    if ($ownership.probe -eq 'phase3') { $paths += 'ue4ss/Mods/Phase3Probe/observations.jsonl' }
    $shots = Join-Path $win64 'ue4ss/Mods/AlignmentBridge/screenshots'
    Assert-PlainPath $shots
    if (Test-Path -LiteralPath $shots -PathType Container) {
        $paths += @(Get-ChildItem -LiteralPath $shots -File -Force | Where-Object Name -match '^img_alignment_\d+_\d+\.png$' |
            ForEach-Object { Get-RelativeName $win64 $_.FullName })
    }
    foreach ($path in $paths) {
        if ($path -in $ownership.files.path -or $path -in $ownership.preexisting_ue4ss.path) { continue }
        $from = Join-Path $win64 $path
        Assert-PlainPath $from
        if (!(Test-Path -LiteralPath $from -PathType Leaf)) { continue }
        $to = Join-Path $archive $path
        $null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($to))
        $hash = Get-Sha256 $from
        Move-Item -LiteralPath $from -Destination $to
        if ((Get-Sha256 $to) -ne $hash) { throw "Archived file failed hash check: $to" }
        Write-Output "ARCHIVED $path SHA-256 $hash"
    }
} finally {
    $lock.ReleaseMutex()
    $lock.Dispose()
}
