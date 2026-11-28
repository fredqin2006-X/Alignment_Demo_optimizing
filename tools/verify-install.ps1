#Requires -Version 7.0
param(
    [Parameter(Mandatory)][string]$Root,
    [Parameter(Mandatory)][string]$Manifest,
    [ValidateSet('Clean','Installed')][string]$State = 'Clean',
    [string]$ReleaseManifest
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'bridge-installation.ps1')
if ($ReleaseManifest -and $State -ne 'Installed') { throw 'Release verification requires -State Installed.' }
$rootPath = (Resolve-Path -LiteralPath $Root).ProviderPath
Assert-PlainPath $rootPath
$entries = [Collections.Generic.Dictionary[string, object]]::new([StringComparer]::Ordinal)
foreach ($line in Get-Content -LiteralPath $Manifest -Encoding utf8) {
    $parts = $line.Split([char]9)
    if ($parts.Length -ne 3 -or !$parts[0] -or $parts[1] -notmatch '^\d+$' -or $parts[2] -notmatch '^[0-9a-f]{64}$') {
        throw 'Invalid game baseline manifest entry.'
    }
    $entries.Add($parts[0].Replace('\', '/'), @([long]$parts[1], $parts[2]))
}
if (!$entries.Count) { throw 'Empty game baseline manifest.' }
$changed = $added = $unexpected = 0
$owned = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
if ($State -eq 'Installed') {
    $win64 = Get-GameWin64 $Root
    $ownership = Read-Ownership $win64
    if (!$ownership) {
        Assert-NoLegacyInstall $win64
        Write-Output 'Missing bridge installation manifest.'
        $unexpected++
    } else {
        $null = $owned.Add($baselinePrefix + $ownershipFile)
        foreach ($file in $ownership.files) { $null = $owned.Add($baselinePrefix + $file.path) }
        foreach ($difference in Get-OwnedDifferences $win64 $ownership) {
            Write-Output "OWNERSHIP $difference"
            $unexpected++
        }
        if ($ownership.game_sha256 -ne (Get-Sha256 (Join-Path $win64 $gameExecutable))) {
            Write-Output 'OWNERSHIP EXE hash differs from installation.'
            $unexpected++
        }
        if ($ReleaseManifest) {
            $release = Read-ReleaseManifest $ReleaseManifest $ownership.allow_write
            if ($ownership.release_sha256 -ne (Get-Sha256 $ReleaseManifest) -or $ownership.version -cne $release.version) {
                Write-Output 'RELEASE installation was not recorded against the supplied manifest.'
                $unexpected++
            }
            $expected = if ($ownership.allow_write) { $release.installed_files.write } else { $release.installed_files.read_only }
            foreach ($difference in Compare-FileRecords $expected $ownership.files) {
                Write-Output "RELEASE $difference"
                $unexpected++
            }
        }
    }
}

foreach ($item in Get-TreeItems $rootPath) {
    $name = Get-RelativeName $rootPath $item.FullName
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        Write-Output "UNSAFE $name"
        $unexpected++
        continue
    }
    if ($item.PSIsContainer) { continue }
    if (!$entries.ContainsKey($name)) {
        Write-Output ('ADDED ' + $name.Replace('/', '\'))
        $added++
        if ($State -eq 'Clean') { $unexpected++ }
        elseif (!$owned.Contains($name)) {
            Write-Output "UNOWNED $name"
            # UE4SS may contain independently owned third-party or generated files.
            if (!$name.StartsWith(($baselinePrefix + 'ue4ss/'), [StringComparison]::OrdinalIgnoreCase)) { $unexpected++ }
        }
    } else {
        $size, $hash = $entries[$name]
        $null = $entries.Remove($name)
        if ($item.Length -ne $size -or (Get-Sha256 $item.FullName) -ne $hash) {
            Write-Output ('CHANGED ' + $name.Replace('/', '\'))
            $changed++
        }
    }
}
$missing = $entries.Count
$entries.Keys | Sort-Object -CaseSensitive | ForEach-Object { Write-Output ('MISSING ' + $_.Replace('/', '\')) }
Write-Output "CHANGED $changed MISSING $missing ADDED $added"
if ($changed -or $missing -or $unexpected) { exit 1 }
exit 0
