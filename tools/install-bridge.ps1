#Requires -Version 7.0
param(
    [Parameter(Mandatory)][string]$Root,
    [Parameter(Mandatory)][string]$UE4SS,
    [Parameter(Mandatory)][string]$NativeDll,
    [switch]$Probe,
    [switch]$Phase3Probe,
    [switch]$AllowWrite,
    [string]$ReleaseManifest
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'bridge-installation.ps1')
$repo = Split-Path $PSScriptRoot -Parent
$win64 = Get-GameWin64 $Root
$lock = Enter-InstallLock $win64
$stage = $null
try {
    Assert-GameClosed $win64
    Assert-NoLegacyInstall $win64
    $contracts = Join-Path $repo 'src/bridge/build-contracts.json'
    $checksum = Assert-SupportedGameBuild $win64 $contracts
    if ($Phase3Probe -and ($Probe -or $checksum -ne '7ead11e2085c690d2c08554a4160d4857c1eb9d7cc866b7bc2a436a44b042f6d')) {
        throw 'The Phase 3 probe requires its tested executable and a separate probe session.'
    }
    $probeMode = if ($Phase3Probe) { 'phase3' } elseif ($Probe) { 'phase2' } else { 'none' }
    if ($ReleaseManifest -and $probeMode -ne 'none') { throw 'A release installation cannot include a development probe.' }
    $version = Get-ProductVersion $repo
    $old = Read-Ownership $win64
    $releaseHash = $null
    if ($ReleaseManifest) {
        $release = Read-ReleaseManifest $ReleaseManifest $AllowWrite
        if ($release.version -cne $version) { throw "Release manifest version $($release.version) differs from VERSION $version." }
        if ($release.build_contract_sha256 -ne (Get-Sha256 $contracts)) {
            throw 'Build contracts differ from the release manifest.'
        }
        $releaseHash = Get-Sha256 $ReleaseManifest
    }
    if ($old) {
        $differences = @(Get-OwnedDifferences $win64 $old)
        $requested = @{
            version = $version; game_sha256 = $checksum; allow_write = [bool]$AllowWrite
            probe = $probeMode; release_sha256 = $releaseHash
        }
        foreach ($field in $requested.Keys | Sort-Object) {
            if ($old[$field] -cne $requested[$field]) {
                $differences += "$($field): installed '$($old[$field])', requested '$($requested[$field])'"
            }
        }
        if ($differences.Count) {
            throw ("Existing installation differs. Uninstall before reinstalling." + [Environment]::NewLine +
                ($differences -join [Environment]::NewLine))
        }
    }

    $stage = New-PrivateStage $repo
    $source = (Resolve-Path -LiteralPath $UE4SS).ProviderPath
    $dll = (Resolve-Path -LiteralPath $NativeDll).ProviderPath
    Stage-BridgePayload $stage $repo $source $dll $AllowWrite $probeMode
    $files = @(Get-TreeRecords $stage)
    foreach ($file in $files) { Assert-OverlayPath $file.path }
    if ($ReleaseManifest) {
        $expected = if ($AllowWrite) { $release.installed_files.write } else { $release.installed_files.read_only }
        $differences = @(Compare-FileRecords $expected $files)
        if ($differences.Count) {
            throw ("Payload differs from the release manifest." + [Environment]::NewLine + ($differences -join [Environment]::NewLine))
        }
    }
    if ($old) {
        $differences = @(Compare-FileRecords $old.files $files)
        if ($differences.Count) {
            throw ("Requested payload differs from the current installation. Uninstall before reinstalling." +
                [Environment]::NewLine + ($differences -join [Environment]::NewLine))
        }
        Write-Output "AlignmentBridge $version already installed."
        return
    }

    $hostDir = Join-Path $win64 'ue4ss'
    $preexisting = @(
        if (Test-Path -LiteralPath $hostDir -PathType Container) {
            foreach ($item in (Get-TreeItems $hostDir | Sort-Object FullName -CaseSensitive)) {
                $name = Get-RelativeName $win64 $item.FullName
                if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { @{path = $name; kind = 'reparse'} }
                elseif ($item.PSIsContainer) { @{path = $name; kind = 'directory'} }
                else { @{path = $name; kind = 'file'; sha256 = Get-Sha256 $item.FullName} }
            }
        }
    )
    $directories = @(Get-TreeItems (Join-Path $stage 'ue4ss') | Where-Object PSIsContainer |
        ForEach-Object { Get-RelativeName $stage $_.FullName })
    $directories = @('ue4ss') + $directories
    $created = @()
    $collisions = @()
    foreach ($directory in $directories) {
        Assert-OverlayPath $directory -Directory
        $target = Join-Path $win64 $directory
        try { Assert-PlainPath $target } catch { $collisions += "UNSAFE $directory"; continue }
        $item = Get-PathItem $target
        if (!$item) { $created += $directory }
        elseif (!$item.PSIsContainer -or $directory -iin @('ue4ss/Mods/AlignmentBridge', 'ue4ss/Mods/Phase2Probe', 'ue4ss/Mods/Phase3Probe')) {
            $collisions += "EXISTING $directory"
        }
    }
    foreach ($file in $files) {
        $target = Join-Path $win64 $file.path
        try { Assert-PlainPath $target } catch { $collisions += "UNSAFE $($file.path)"; continue }
        if (Get-PathItem $target) { $collisions += "EXISTING $($file.path)" }
    }
    if ($collisions.Count) {
        throw ("Installation would collide with existing paths." + [Environment]::NewLine + ($collisions -join [Environment]::NewLine))
    }
    if ((Get-Sha256 (Join-Path $win64 $gameExecutable)) -ne $checksum) {
        throw 'E_VERSION_MISMATCH: The game executable changed during installation preparation.'
    }

    $ownership = [ordered]@{
        format = 1; version = $version; game_sha256 = $checksum; allow_write = [bool]$AllowWrite
        probe = $probeMode; release_sha256 = $releaseHash
        preexisting_ue4ss = $preexisting; created_directories = $created; files = $files
    }
    # Persist ownership first, so interrupted publication has an uninstall path.
    $marker = Join-Path $win64 $ownershipFile
    $tempMarker = "$marker.$([guid]::NewGuid().ToString('N')).tmp"
    [IO.File]::WriteAllText($tempMarker, ($ownership | ConvertTo-Json -Depth 16) + [char]10)
    try { [IO.File]::Move($tempMarker, $marker) }
    finally { if (Test-Path -LiteralPath $tempMarker -PathType Leaf) { [IO.File]::Delete($tempMarker) } }
    try {
        foreach ($directory in $created) {
            $target = Join-Path $win64 $directory
            Assert-PlainPath $target
            if (Get-PathItem $target) { throw "Directory appeared during install: $directory" }
            $null = [IO.Directory]::CreateDirectory($target)
        }
        # Publish the loader last.
        foreach ($file in ($files | Sort-Object { $_.path -eq 'dwmapi.dll' })) {
            $target = Join-Path $win64 $file.path
            Assert-PlainPath $target
            [IO.File]::Copy((Join-Path $stage $file.path), $target, $false)
        }
    } catch {
        throw "Install was interrupted. Run uninstall-bridge.ps1 before retrying. $($_.Exception.Message)"
    }
    Write-Output "Installed AlignmentBridge $version in $win64"
} finally {
    try { if ($stage) { Remove-PrivateStage $stage $repo } }
    finally { $lock.ReleaseMutex(); $lock.Dispose() }
}
