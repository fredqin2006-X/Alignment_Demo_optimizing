# Shared by the installer, verifier, and release build.
$script:ownershipFile = '.alignment-bridge-install.json'
$script:legacyMarker = 'ue4ss/.alignment-bridge-owned'
$script:gameExecutable = 'DSGame-Win64-Shipping.exe'
$script:baselinePrefix = 'DSGame/Binaries/Win64/'
$script:productVersionPattern = '^[0-9]+\.[0-9]+\.[0-9]+(-dev)?\z'

function Get-ProductVersion([string]$Repo) {
    $file = Join-Path $Repo 'VERSION'
    if (!(Test-Path -LiteralPath $file -PathType Leaf)) { throw 'Root VERSION is missing.' }
    $version = [IO.File]::ReadAllText($file).Trim()
    if ($version -cnotmatch $script:productVersionPattern) { throw "Invalid root VERSION: $version" }
    return $version
}

function Get-PathItem([string]$Path) {
    Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
}

function Assert-PlainPath([string]$Path) {
    $cursor = $Path
    while ($cursor) {
        $item = Get-PathItem $cursor
        if ($item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "Reparse point is outside installation ownership: $cursor"
        }
        $cursor = [IO.Path]::GetDirectoryName($cursor)
    }
}

function Get-GameWin64([string]$Root) {
    $win64 = (Resolve-Path -LiteralPath (Join-Path $Root 'DSGame/Binaries/Win64')).ProviderPath
    Assert-PlainPath (Join-Path $win64 $script:gameExecutable)
    if (!(Test-Path -LiteralPath (Join-Path $win64 $script:gameExecutable) -PathType Leaf)) {
        throw 'ALIGNMENT Shipping executable not found.'
    }
    return $win64
}

function Get-Sha256([string]$Path) {
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Assert-SupportedGameBuild([string]$Win64, [string]$ContractsPath) {
    $checksum = Get-Sha256 (Join-Path $Win64 $script:gameExecutable)
    $contracts = Get-Content -LiteralPath $ContractsPath -Raw | ConvertFrom-Json -AsHashtable
    if (!$contracts.Contains($checksum)) {
        throw "E_VERSION_MISMATCH: EXE SHA-256 $checksum has no build contract. Install and launch are blocked pending compatibility testing, including read-only behavior."
    }
    return $checksum
}

function Assert-GameClosed([string]$Win64) {
    if (Get-Process DSGame-Win64-Shipping -ErrorAction SilentlyContinue |
        Where-Object Path -eq (Join-Path $Win64 $script:gameExecutable)) {
        throw 'Close the selected game instance before changing its bridge installation.'
    }
}

function Enter-InstallLock([string]$Win64) {
    $digest = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData(
        [Text.Encoding]::UTF8.GetBytes($Win64.ToUpperInvariant())))
    $mutex = [Threading.Mutex]::new($false, "AlignmentBridge-$digest")
    try {
        if (!$mutex.WaitOne(0)) {
            $mutex.Dispose()
            throw 'Another bridge installation or removal is in progress for this game.'
        }
    } catch [Threading.AbandonedMutexException] {
        # The persisted ownership manifest covers any partial publication.
    }
    return $mutex
}

function Get-TreeItems([string]$Root) {
    foreach ($item in Get-ChildItem -LiteralPath $Root -Force) {
        $item
        if ($item.PSIsContainer -and !($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            Get-TreeItems $item.FullName
        }
    }
}

function Get-RelativeName([string]$Root, [string]$Path) {
    return [IO.Path]::GetRelativePath($Root, $Path).Replace('\', '/')
}

function Get-FileRecord([string]$Root, [IO.FileInfo]$Item) {
    if ($Item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw "Unexpected reparse point: $($Item.FullName)"
    }
    return [ordered]@{path = Get-RelativeName $Root $Item.FullName; sha256 = Get-Sha256 $Item.FullName}
}

function Get-TreeRecords([string]$Root, [string]$Tree = $Root) {
    Assert-PlainPath $Tree
    $files = [Collections.Generic.SortedDictionary[string, object]]::new([StringComparer]::Ordinal)
    foreach ($item in Get-TreeItems $Tree) {
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Unexpected reparse point: $($item.FullName)" }
        if (!$item.PSIsContainer) {
            $entry = Get-FileRecord $Root $item
            $files.Add($entry.path, $entry)
        }
    }
    $files.Values
}

function Assert-OverlayPath([string]$Path, [switch]$Directory) {
    if ($Path -ceq 'ue4ss' -and $Directory) { return }
    if ($Path -ceq 'dwmapi.dll' -and !$Directory) { return }
    if (!$Path.StartsWith('ue4ss/', [StringComparison]::Ordinal) -or $Path -ieq $script:legacyMarker) {
        throw "Invalid ownership path: $Path"
    }
    foreach ($piece in $Path.Split('/')) {
        if ($piece -match '(^$|[. ]$|[\\:<>"|?*\x00-\x1F]|^(CON|PRN|AUX|NUL|COM[0-9¹²³]|LPT[0-9¹²³])(\.|$))') {
            throw "Invalid ownership path: $Path"
        }
    }
}

function Assert-FileRecords($Records) {
    if (!$Records -or $Records -isnot [array]) { throw 'Expected a nonempty file inventory.' }
    $paths = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($record in $Records) {
        if ($record.path -isnot [string] -or $record.sha256 -notmatch '^[0-9a-f]{64}$' -or !$paths.Add($record.path)) {
            throw "Invalid file inventory entry: $($record.path)"
        }
    }
}

function Read-Ownership([string]$Win64) {
    $file = Join-Path $Win64 $script:ownershipFile
    Assert-PlainPath $file
    if (!(Get-PathItem $file)) { return }
    $data = Get-Content -LiteralPath $file -Raw | ConvertFrom-Json -AsHashtable
    if ($data.format -ne 1 -or $data.version -isnot [string] -or $data.version -cnotmatch $script:productVersionPattern -or
        $data.game_sha256 -notmatch '^[0-9a-f]{64}$' -or $data.allow_write -isnot [bool] -or
        $data.probe -cnotin @('none', 'phase2', 'phase3') -or
        ($null -ne $data.release_sha256 -and $data.release_sha256 -notmatch '^[0-9a-f]{64}$') -or
        $data.created_directories -isnot [array] -or $data.preexisting_ue4ss -isnot [array]) {
        throw "Invalid installation manifest: $file"
    }
    Assert-FileRecords $data.files
    foreach ($record in $data.files) { Assert-OverlayPath $record.path }
    $paths = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($directory in $data.created_directories) {
        if ($directory -isnot [string] -or !$paths.Add($directory)) { throw 'Invalid owned directory list.' }
        Assert-OverlayPath $directory -Directory
    }
    return $data
}

function Assert-NoLegacyInstall([string]$Win64) {
    $marker = Join-Path $Win64 $script:legacyMarker
    Assert-PlainPath $marker
    if (!(Get-PathItem $marker)) { return }
    if ((Test-Path -LiteralPath $marker -PathType Leaf) -and
        (Get-Content -LiteralPath $marker -Raw).Trim() -eq 'AlignmentBridge 0.1.0') {
        throw ('Legacy AlignmentBridge 0.1.0 has no per-file ownership hashes. With the game closed, ' +
            'move dwmapi.dll and the entire ue4ss directory as-is into a backup outside the game. ' +
            'Verify clean game files, install 1.0.0, and retain the backup for recovery. ' +
            'Restore separately identified third-party files only to unoccupied paths. For rollback, ' +
            'uninstall 1.0.0 and restore the backup only when both destinations are vacant.')
    }
    throw "Unrecognized legacy install marker: $marker"
}

function Get-OwnedDifferences([string]$Win64, $Ownership) {
    foreach ($directory in $Ownership.created_directories) {
        $target = Join-Path $Win64 $directory
        try { Assert-PlainPath $target } catch { "UNSAFE $directory"; continue }
        if (!(Test-Path -LiteralPath $target -PathType Container)) { "MISSING DIRECTORY $directory" }
    }
    foreach ($entry in $Ownership.files) {
        $file = Join-Path $Win64 $entry.path
        try { Assert-PlainPath $file } catch { "UNSAFE $($entry.path)"; continue }
        $item = Get-PathItem $file
        if (!$item) { "MISSING $($entry.path)" }
        elseif ($item.PSIsContainer -or (Get-Sha256 $file) -ne $entry.sha256) { "MODIFIED $($entry.path)" }
    }
}

function Compare-FileRecords($Expected, $Actual) {
    $remaining = [Collections.Generic.Dictionary[string, string]]::new([StringComparer]::Ordinal)
    foreach ($entry in $Expected) { $remaining.Add($entry.path, $entry.sha256) }
    foreach ($entry in $Actual) {
        if (!$remaining.ContainsKey($entry.path)) { "EXTRA $($entry.path)"; continue }
        if ($remaining[$entry.path] -ne $entry.sha256) { "HASH $($entry.path)" }
        $null = $remaining.Remove($entry.path)
    }
    foreach ($path in $remaining.Keys) { "MISSING $path" }
}

function New-PrivateStage([string]$Repo) {
    $path = Join-Path $Repo ('build/bridge-stage-' + [guid]::NewGuid().ToString('N'))
    Assert-PlainPath $path
    return [IO.Directory]::CreateDirectory($path).FullName
}

function Remove-PrivateStage([string]$Stage, [string]$Repo) {
    $root = [IO.Path]::GetFullPath((Join-Path $Repo 'build'))
    if ([IO.Path]::GetDirectoryName($Stage) -ne $root -or [IO.Path]::GetFileName($Stage) -cnotmatch '^bridge-stage-[a-f0-9]{32}$') {
        throw "Invalid staging directory: $Stage"
    }
    Assert-PlainPath $Stage
    Remove-Item -LiteralPath $Stage -Recurse -Force
}

function Stage-BridgePayload(
    [string]$Stage, [string]$Repo, [string]$UE4SS, [string]$NativeDll,
    [bool]$AllowWrite, [string]$ProbeMode
) {
    $loader = Join-Path $UE4SS 'dwmapi.dll'
    $sourceHost = Join-Path $UE4SS 'ue4ss'
    Assert-PlainPath $loader
    Assert-PlainPath $sourceHost
    Assert-PlainPath $NativeDll
    foreach ($required in @($loader, (Join-Path $sourceHost 'UE4SS.dll'), (Join-Path $sourceHost 'UE4SS-settings.ini'), $NativeDll)) {
        if (!(Test-Path -LiteralPath $required -PathType Leaf)) { throw "Required payload file missing: $required" }
    }
    foreach ($item in Get-TreeItems $sourceHost) {
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Reparse point in UE4SS payload: $($item.FullName)" }
    }
    Copy-Item -LiteralPath $loader -Destination $Stage
    Copy-Item -LiteralPath $sourceHost -Destination $Stage -Recurse -Force
    $stageHost = Join-Path $Stage 'ue4ss'
    $stageMods = Join-Path $stageHost 'Mods'
    $mod = Join-Path $stageMods 'AlignmentBridge'
    foreach ($reserved in @($mod, (Join-Path $stageMods 'Phase2Probe'), (Join-Path $stageMods 'Phase3Probe'), (Join-Path $Stage $script:legacyMarker))) {
        if (Get-PathItem $reserved) { throw "UE4SS payload contains a reserved bridge path: $reserved" }
    }
    $scripts = [IO.Directory]::CreateDirectory((Join-Path $mod 'scripts')).FullName
    $null = [IO.Directory]::CreateDirectory((Join-Path $mod 'screenshots'))
    Copy-Item -LiteralPath $NativeDll -Destination (Join-Path $mod 'alignment_native.dll')
    $config = Get-Content -LiteralPath (Join-Path $Repo 'src/bridge/config.json') -Raw | ConvertFrom-Json -AsHashtable
    $config.allow_write = $AllowWrite
    [IO.File]::WriteAllText((Join-Path $mod 'config.json'), ($config | ConvertTo-Json -Depth 32) + [char]10)
    $lua = @(Get-ChildItem -LiteralPath (Join-Path $Repo 'src/bridge/lua') -File -Filter '*.lua')
    if (!$lua -or 'main.lua' -cnotin $lua.Name) { throw 'Missing bridge Lua entry point.' }
    $lua | Copy-Item -Destination $scripts
    $settings = Join-Path $stageHost 'UE4SS-settings.ini'
    $ini = [IO.File]::ReadAllText($settings) -replace '(?m)^(GuiConsoleEnabled|ConsoleEnabled)\s*=\s*1\b', '$1 = 0'
    $enabled = @('AlignmentBridge : 1')
    if ($ProbeMode -ne 'none') {
        $probeName = if ($ProbeMode -eq 'phase3') { 'Phase3Probe' } else { 'Phase2Probe' }
        Copy-Item -LiteralPath (Join-Path $Repo "probe/lua/$probeName") -Destination $stageMods -Recurse
        $enabled += "$probeName : 1"
    }
    if ($ProbeMode -eq 'phase2') {
        $dumpDir = [IO.Directory]::CreateDirectory((Join-Path $Repo 'probe/dumps/7ead11e2')).FullName
        $ini = $ini -replace '(?m)^OutputPath\s*=[^\r\n]*', "OutputPath = $dumpDir"
    }
    [IO.File]::WriteAllText($settings, $ini)
    [IO.File]::WriteAllLines((Join-Path $stageMods 'mods.txt'), $enabled)
}

function Read-ReleaseManifest([string]$Manifest, [bool]$AllowWrite) {
    $release = Get-Content -LiteralPath $Manifest -Raw | ConvertFrom-Json -AsHashtable
    if ($release.format -ne 1 -or $release.version -isnot [string] -or $release.version -cnotmatch $script:productVersionPattern -or
        $release.source_commit -notmatch '^[0-9a-f]{40,64}$') { throw 'Invalid release manifest.' }
    $files = if ($AllowWrite) { ,$release.installed_files.write } else { ,$release.installed_files.read_only }
    Assert-FileRecords $files
    foreach ($file in $files) { Assert-OverlayPath $file.path }
    return $release
}
