#Requires -Version 7.0
param([Parameter(Mandatory)][string]$Root)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'bridge-installation.ps1')
$win64 = Get-GameWin64 $Root
$lock = Enter-InstallLock $win64
try {
    Assert-GameClosed $win64
    $ownership = Read-Ownership $win64
    if (!$ownership) {
        Assert-NoLegacyInstall $win64
        foreach ($name in @('dwmapi.dll', 'ue4ss')) {
            if (Get-PathItem (Join-Path $win64 $name)) { Write-Output "RETAINED UNOWNED $name" }
        }
        Write-Output 'No AlignmentBridge installation manifest.'
        return
    }

    $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    # Deactivate the loader first if its hash still establishes ownership.
    foreach ($file in ($ownership.files | Sort-Object { $_.path -ne 'dwmapi.dll' })) {
        $target = Join-Path $win64 $file.path
        $null = $seen.Add($file.path)
        try { Assert-PlainPath $target } catch { Write-Output "RETAINED UNSAFE $($file.path)"; continue }
        $item = Get-PathItem $target
        if (!$item) { Write-Output "MISSING $($file.path)"; continue }
        if ($item.PSIsContainer -or (Get-Sha256 $target) -ne $file.sha256) {
            Write-Output "RETAINED MODIFIED $($file.path)"
            continue
        }
        [IO.File]::Delete($target)
    }
    foreach ($directory in ($ownership.created_directories | Sort-Object { $_.Length } -Descending)) {
        $target = Join-Path $win64 $directory
        try { Assert-PlainPath $target } catch { Write-Output "RETAINED UNSAFE $directory"; continue }
        $item = Get-PathItem $target
        if (!$item) { continue }
        if (!$item.PSIsContainer) { Write-Output "RETAINED MODIFIED $directory"; continue }
        if (!(Get-ChildItem -LiteralPath $target -Force | Select-Object -First 1)) {
            [IO.Directory]::Delete($target)
        }
    }
    $hostDir = Join-Path $win64 'ue4ss'
    $hostItem = Get-PathItem $hostDir
    if ($hostItem -and $hostItem.PSIsContainer -and !($hostItem.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        foreach ($item in (Get-TreeItems $hostDir | Sort-Object FullName -CaseSensitive)) {
            $name = Get-RelativeName $win64 $item.FullName
            if ((!$item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) -and !$seen.Contains($name)) {
                Write-Output "RETAINED UNOWNED $name"
            }
        }
    }
    [IO.File]::Delete((Join-Path $win64 $ownershipFile))
    Write-Output "Uninstalled owned AlignmentBridge $($ownership.version) files."
} finally {
    $lock.ReleaseMutex()
    $lock.Dispose()
}
