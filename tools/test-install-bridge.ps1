#Requires -Version 7.0
# Run against synthetic files only. The fixture never launches an executable.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'bridge-installation.ps1')
$repo = Split-Path -Parent $PSScriptRoot
$stage = New-PrivateStage $repo

function Write-FixtureFile([string]$Path, [string]$Content) {
    $null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Path))
    [IO.File]::WriteAllText($Path, $Content)
}
function Assert-Fixture($Condition, [string]$Message) {
    if (!$Condition) { throw "Fixture failed: $Message" }
}
function Invoke-ExpectedFailure([scriptblock]$Action, [string]$Pattern) {
    try { $null = & $Action }
    catch {
        if ($_.Exception.Message -notmatch $Pattern) { throw }
        return $_.Exception.Message
    }
    throw "Fixture unexpectedly succeeded: $Pattern"
}
function Assert-TreeEquals($Expected, [string]$Root) {
    $difference = @(Compare-FileRecords $Expected @(Get-TreeRecords $Root))
    Assert-Fixture (!$difference) ($difference -join ', ')
}

try {
    $scripts = Join-Path $stage 'tools'
    $null = [IO.Directory]::CreateDirectory($scripts)
    foreach ($tool in @('bridge-installation', 'dependencies', 'dev-env', 'install-bridge', 'uninstall-bridge', 'make-manifest', 'verify-install')) {
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot "$tool.ps1") -Destination $scripts
    }
    $install = Join-Path $scripts 'install-bridge.ps1'
    $uninstall = Join-Path $scripts 'uninstall-bridge.ps1'
    $verify = Join-Path $scripts 'verify-install.ps1'
    $makeBaseline = Join-Path $scripts 'make-manifest.ps1'
    $dev = Join-Path $scripts 'dev-env.ps1'
    $version = Join-Path $stage 'VERSION'
    $invalidVersions = @('1.1.0-rc1', '1.1.0-alpha', '1.1.0+build', '1.1.0-DEV')
    Write-FixtureFile $version '1.0.0'
    $game = Join-Path $stage 'game'
    $win64 = Join-Path $game 'DSGame/Binaries/Win64'
    $exe = Join-Path $win64 'DSGame-Win64-Shipping.exe'
    $asset = Join-Path $game 'DSGame/Content/Paks/fixture.pak'
    Write-FixtureFile $exe 'fixture executable, never run'
    Write-FixtureFile $asset 'vanilla asset'
    $hash = Get-Sha256 $exe
    $contract = Join-Path $stage 'src/bridge/build-contracts.json'
    Write-FixtureFile $contract (@{ $hash = @{ levels = @('MapLevel05'); features = @('road_create') } } | ConvertTo-Json)
    Write-FixtureFile (Join-Path $stage 'src/bridge/config.json') '{"enabled":true,"allow_write":false}'
    Write-FixtureFile (Join-Path $stage 'src/bridge/lua/main.lua') '-- synthetic bridge Lua'
    Write-FixtureFile (Join-Path $stage 'probe/lua/Phase3Probe/scripts/main.lua') '-- synthetic probe Lua'
    $ue4ss = Join-Path $stage 'ue4ss-src'
    Write-FixtureFile (Join-Path $ue4ss 'dwmapi.dll') 'loader'
    Write-FixtureFile (Join-Path $ue4ss 'ue4ss/UE4SS.dll') 'UE4SS'
    Write-FixtureFile (Join-Path $ue4ss 'ue4ss/UE4SS-settings.ini') "ConsoleEnabled = 1$([char]10)GuiConsoleEnabled = 1"
    Write-FixtureFile (Join-Path $ue4ss 'ue4ss/Mods/mods.txt') 'bundled defaults'
    $dll = Join-Path $stage 'fixture-native.dll'
    Write-FixtureFile $dll 'native bridge'
    $argsForInstall = @{ Root = $game; UE4SS = $ue4ss; NativeDll = $dll }
    $baseline = Join-Path $stage 'baseline.txt'
    $null = & $makeBaseline -Root $game -Out $baseline
    $vanilla = @(Get-TreeRecords $game)
    $marker = Join-Path $win64 $ownershipFile

    $first = & $install @argsForInstall
    Assert-Fixture ($first -match 'Installed AlignmentBridge 1.0.0') 'first install'
    $installed = @(Get-TreeRecords $game)
    $again = & $install @argsForInstall
    Assert-Fixture ($again -match 'already installed') 'same configuration'
    Assert-TreeEquals $installed $game
    $null = Invoke-ExpectedFailure { & $install @argsForInstall -AllowWrite } 'allow_write'
    Write-FixtureFile $version '1.1.0'
    $null = Invoke-ExpectedFailure { & $install @argsForInstall } "installed '1\.0\.0', requested '1\.1\.0'"
    Write-FixtureFile $version '1.1.0-dev'
    $null = Invoke-ExpectedFailure { & $install @argsForInstall } "installed '1\.0\.0', requested '1\.1\.0-dev'"
    foreach ($invalidVersion in $invalidVersions) {
        Write-FixtureFile $version $invalidVersion
        $null = Invoke-ExpectedFailure { Get-ProductVersion $stage } 'Invalid root VERSION'
    }
    Write-FixtureFile $version '1.0.0'
    Write-FixtureFile $dll 'new native bits at the same version'
    $null = Invoke-ExpectedFailure { & $install @argsForInstall } 'HASH ue4ss/Mods/AlignmentBridge/alignment_native.dll'
    Write-FixtureFile $dll 'native bridge'
    Assert-TreeEquals $installed $game
    $output = & $verify -Root $game -Manifest $baseline -State Installed
    Assert-Fixture ($LASTEXITCODE -eq 0 -and ($output -match 'CHANGED 0 MISSING 0 ADDED [1-9]')) 'installed file-by-file verification'
    $originalMarker = [IO.File]::ReadAllText($marker)
    Assert-Fixture ((Read-Ownership $win64).version -ceq '1.0.0') 'numeric installation manifest version'
    foreach ($invalidVersion in $invalidVersions) {
        $invalid = $originalMarker | ConvertFrom-Json -AsHashtable
        $invalid.version = $invalidVersion
        Write-FixtureFile $marker ($invalid | ConvertTo-Json -Depth 16)
        $null = Invoke-ExpectedFailure { Read-Ownership $win64 } 'Invalid installation manifest'
    }
    Write-FixtureFile $marker $originalMarker
    $invalid = Read-Ownership $win64
    $invalid.files += @{path = 'ue4ss/../../../../Content/Paks/fixture.pak'; sha256 = Get-Sha256 $asset}
    Write-FixtureFile $marker ($invalid | ConvertTo-Json -Depth 16)
    $null = Invoke-ExpectedFailure { & $uninstall -Root $game } 'Invalid ownership path'
    Write-FixtureFile $marker $originalMarker
    Assert-TreeEquals $installed $game
    Write-Output 'PASS first install, no-op reinstall, mode/version/payload refusal and installed asset verification'
    Write-Output 'PASS malformed ownership path is rejected before removing any file'

    $config = Join-Path $win64 'ue4ss/Mods/AlignmentBridge/config.json'
    [IO.File]::Delete($config)
    $half = @(Get-TreeRecords $game)
    $null = Invoke-ExpectedFailure { & $install @argsForInstall } 'MISSING ue4ss/Mods/AlignmentBridge/config.json'
    Assert-TreeEquals $half $game
    $output = & $uninstall -Root $game
    Assert-Fixture ($output -match 'MISSING ue4ss/Mods/AlignmentBridge/config.json') 'half-install uninstall'
    Assert-TreeEquals $vanilla $game
    $null = & $install @argsForInstall -AllowWrite
    Assert-Fixture ((Get-Content -LiteralPath $config -Raw | ConvertFrom-Json).allow_write) 'write-enabled reinstall'
    $null = & $uninstall -Root $game
    $output = & $verify -Root $game -Manifest $baseline -State Clean
    Assert-Fixture ($LASTEXITCODE -eq 0 -and ($output -match 'CHANGED 0 MISSING 0 ADDED 0')) 'vanilla verification after half-install recovery'
    Write-Output 'PASS half-install refuses repair, uninstall reconciles owned hashes, clean baseline returns 0/0/0'

    $thirdParty = Join-Path $win64 'ue4ss/Mods/ThirdParty/scripts/main.lua'
    Write-FixtureFile $thirdParty 'existing third-party bytes'
    $originalThirdParty = Get-Sha256 $thirdParty
    $null = & $install @argsForInstall
    $ownership = Read-Ownership $win64
    $record = $ownership.preexisting_ue4ss | Where-Object path -eq 'ue4ss/Mods/ThirdParty/scripts/main.lua'
    Assert-Fixture ($record.sha256 -eq $originalThirdParty) 'preexisting third-party inventory'
    Write-FixtureFile $config '{"user_edits":true}'
    $output = & $verify -Root $game -Manifest $baseline -State Installed
    Assert-Fixture ($LASTEXITCODE -eq 1 -and ($output -match 'OWNERSHIP MODIFIED ue4ss/Mods/AlignmentBridge/config.json')) 'installed verification detects hash drift'
    $null = Invoke-ExpectedFailure { & $install @argsForInstall } 'MODIFIED ue4ss/Mods/AlignmentBridge/config.json'
    $afterInstall = Join-Path $win64 'ue4ss/Mods/AlignmentBridge/screenshots/user.txt'
    Write-FixtureFile $afterInstall 'user output'
    $out = & $uninstall -Root $game
    Assert-Fixture ($out -match 'RETAINED MODIFIED ue4ss/Mods/AlignmentBridge/config.json') 'modified file receipt'
    Assert-Fixture ($out -match 'RETAINED UNOWNED ue4ss/Mods/ThirdParty/scripts/main.lua') 'preexisting file receipt'
    Assert-Fixture ($out -match 'RETAINED UNOWNED ue4ss/Mods/AlignmentBridge/screenshots/user.txt') 'post-install file receipt'
    Assert-Fixture ((Get-Sha256 $thirdParty) -eq $originalThirdParty) 'preexisting third-party file preserved'
    Assert-Fixture (([IO.File]::ReadAllText($afterInstall) -eq 'user output') -and ([IO.File]::ReadAllText($config) -eq '{"user_edits":true}')) 'unowned and modified files preserved'
    $loader = Join-Path $win64 'dwmapi.dll'
    Assert-Fixture (!(Get-PathItem $loader) -and !(Get-PathItem $marker)) 'owned loader and manifest removed'
    Write-FixtureFile $loader 'foreign loader'
    $foreign = @(Get-TreeRecords $game)
    $null = Invoke-ExpectedFailure { & $install @argsForInstall } 'EXISTING dwmapi.dll'
    Assert-TreeEquals $foreign $game
    Write-Output 'PASS modified, third-party and generated files retained and listed, foreign loader collision refused'

    $legacyHost = Join-Path $win64 'ue4ss'
    $legacy = Join-Path $win64 $legacyMarker
    Write-FixtureFile $legacy 'AlignmentBridge 0.1.0'
    $legacyFiles = @(Get-TreeRecords $game)
    $null = Invoke-ExpectedFailure { & $install @argsForInstall } 'Legacy AlignmentBridge 0.1.0'
    $null = Invoke-ExpectedFailure { & $uninstall -Root $game } 'backup outside the game'
    Assert-TreeEquals $legacyFiles $game
    $backup = [IO.Directory]::CreateDirectory((Join-Path $stage 'legacy-backup')).FullName
    [IO.Directory]::Move($legacyHost, (Join-Path $backup 'ue4ss'))
    [IO.File]::Move($loader, (Join-Path $backup 'dwmapi.dll'))
    $backupFiles = @(Get-TreeRecords $backup)
    Assert-TreeEquals $vanilla $game
    $null = & $install @argsForInstall
    Assert-TreeEquals $backupFiles $backup
    $null = & $uninstall -Root $game
    Assert-TreeEquals $vanilla $game
    [IO.Directory]::Move((Join-Path $backup 'ue4ss'), $legacyHost)
    [IO.File]::Move((Join-Path $backup 'dwmapi.dll'), $loader)
    Assert-TreeEquals $legacyFiles $game
    Write-Output 'PASS legacy marker stops install/uninstall, backup migration and rollback preserve all original bytes'

    # Generate a minimal release receipt from the two actual staged mode variants.
    [IO.Directory]::Move($legacyHost, (Join-Path $backup 'ue4ss'))
    [IO.File]::Move($loader, (Join-Path $backup 'dwmapi.dll'))
    $modes = [ordered]@{}
    foreach ($mode in @('read_only', 'write')) {
        $payload = [IO.Directory]::CreateDirectory((Join-Path $stage "payload-$mode")).FullName
        Stage-BridgePayload $payload $stage $ue4ss $dll ($mode -eq 'write') 'none'
        $modes[$mode] = @(Get-TreeRecords $payload)
    }
    $release = Join-Path $stage 'manifest.json'
    $releaseFixture = [ordered]@{format = 1; version = '1.0.0'; source_commit = ('1' * 40)
        build_contract_sha256 = Get-Sha256 $contract; installed_files = $modes}
    foreach ($invalidVersion in $invalidVersions) {
        $releaseFixture.version = $invalidVersion
        Write-FixtureFile $release ($releaseFixture | ConvertTo-Json -Depth 16)
        $null = Invoke-ExpectedFailure { Read-ReleaseManifest $release $true } 'Invalid release manifest'
    }
    $releaseFixture.version = '1.0.0'
    Write-FixtureFile $release ($releaseFixture | ConvertTo-Json -Depth 16)
    $null = & $install @argsForInstall -AllowWrite -ReleaseManifest $release
    $output = & $verify -Root $game -Manifest $baseline -State Installed -ReleaseManifest $release
    Assert-Fixture ($LASTEXITCODE -eq 0 -and ($output -match 'CHANGED 0 MISSING 0 ADDED [1-9]')) 'release payload matches installed game'
    $null = & $uninstall -Root $game
    Write-FixtureFile $dll 'tampered native binary'
    $null = Invoke-ExpectedFailure { & $install @argsForInstall -ReleaseManifest $release } 'HASH ue4ss/Mods/AlignmentBridge/alignment_native.dll'
    Write-FixtureFile $dll 'native bridge'
    Assert-TreeEquals $vanilla $game
    Write-Output 'PASS release payload verification and pre-publication tamper refusal'

    Write-FixtureFile $version '1.1.0-dev'
    $releaseFixture.version = '1.1.0-dev'
    Write-FixtureFile $release ($releaseFixture | ConvertTo-Json -Depth 16)
    $output = & $install @argsForInstall -AllowWrite -ReleaseManifest $release
    Assert-Fixture ($output -match 'Installed AlignmentBridge 1\.1\.0-dev') 'development version install after uninstall'
    Assert-Fixture ((Read-Ownership $win64).version -ceq '1.1.0-dev') 'development installation manifest version'
    $development = @(Get-TreeRecords $game)
    $output = & $install @argsForInstall -AllowWrite -ReleaseManifest $release
    Assert-Fixture ($output -match 'AlignmentBridge 1\.1\.0-dev already installed') 'same development version reinstall'
    Assert-TreeEquals $development $game
    $output = & $verify -Root $game -Manifest $baseline -State Installed -ReleaseManifest $release
    Assert-Fixture ($LASTEXITCODE -eq 0 -and ($output -match 'CHANGED 0 MISSING 0 ADDED [1-9]')) 'development release and ownership verification'
    Write-FixtureFile $version '1.0.0'
    $null = Invoke-ExpectedFailure { & $install @argsForInstall -AllowWrite } "installed '1\.1\.0-dev', requested '1\.0\.0'"
    Assert-TreeEquals $development $game
    $output = & $uninstall -Root $game
    Assert-Fixture ($output -match 'Uninstalled owned AlignmentBridge 1\.1\.0-dev files') 'development version uninstall'
    Assert-TreeEquals $vanilla $game
    $null = & $install @argsForInstall
    Assert-TreeEquals $installed $game
    $null = & $uninstall -Root $game
    Assert-TreeEquals $vanilla $game
    Write-Output 'PASS version formats, development install and no-op reinstall, verified uninstall and rollback'

    $null = Invoke-ExpectedFailure { & $install @argsForInstall -Phase3Probe } 'Phase 3 probe requires its tested executable'
    $payload = [IO.Directory]::CreateDirectory((Join-Path $stage 'payload-phase3')).FullName
    Stage-BridgePayload $payload $stage $ue4ss $dll $false 'phase3'
    Assert-Fixture (Test-Path -LiteralPath (Join-Path $payload 'ue4ss/Mods/Phase3Probe/scripts/main.lua') -PathType Leaf) 'Phase3 probe staging'
    Assert-Fixture ((Get-Content -LiteralPath (Join-Path $payload 'ue4ss/Mods/mods.txt')) -contains 'Phase3Probe : 1') 'Phase3 probe enabled'
    Write-Output 'PASS optional Phase3 probe stages and enables the probe, other supported EXE is refused'

    Write-FixtureFile $exe 'unknown executable fixture, never run'
    $currentBaseline = Join-Path $stage 'updated-baseline.txt'
    $null = & $makeBaseline -Root $game -Out $currentBaseline
    $output = & $verify -Root $game -Manifest $baseline -State Clean
    Assert-Fixture ($LASTEXITCODE -eq 1 -and ($output -match 'CHANGED 1 MISSING 0 ADDED 0')) 'old game integrity baseline detects update'
    $output = & $verify -Root $game -Manifest $currentBaseline -State Clean
    Assert-Fixture ($LASTEXITCODE -eq 0 -and ($output -match 'CHANGED 0 MISSING 0 ADDED 0')) 'new baseline does not grant compatibility'
    foreach ($allowWrite in @($false, $true)) {
        $null = Invoke-ExpectedFailure { & $install @argsForInstall -AllowWrite:$allowWrite } 'E_VERSION_MISMATCH'
    }
    $errorText = Invoke-ExpectedFailure { & $dev -StartGame -GameRoot $game } 'E_VERSION_MISMATCH'
    Assert-Fixture (!(Get-PathItem $marker) -and !(Get-ChildItem -LiteralPath (Join-Path $stage 'build') -Filter 'test-user-*')) 'unknown build leaves no installation or test user'
    Write-Output "PASS clean integrity and write compatibility are independent. $errorText"
    Write-Output 'WP5 installer fixtures passed.'
} finally { Remove-PrivateStage $stage $repo }
