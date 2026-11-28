#Requires -Version 7.0
<#
.SYNOPSIS
Build the Win64 bridge, roadkit and MCP server and run the offline tests.
.DESCRIPTION
Run from a clone with PowerShell 7, Windows tar.exe and curl.exe, Python 3,
and Node.js with npm (see src/mcp-server/package.json). The first run needs
network access. Portable dependencies and native outputs stay under build/.
#>
param(
    [ValidateRange(1, 128)]
    [int]$Jobs = [Math]::Min([Environment]::ProcessorCount, 8),
    [switch]$StartGame,
    [string]$GameRoot = 'F:\SteamLibrary\steamapps\common\ALIGNMENT_Demo',
    [switch]$CleanBuild,
    [switch]$Offline
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'bridge-installation.ps1')
. (Join-Path $PSScriptRoot 'dependencies.ps1')
if ($StartGame) {
    if ($CleanBuild -or $Offline) { throw 'Build switches cannot be used with -StartGame.' }
    $win64 = Get-GameWin64 $GameRoot
    $null = Assert-SupportedGameBuild $win64 (Join-Path $repo 'src/bridge/build-contracts.json')
    if (Get-Process DSGame-Win64-Shipping -ErrorAction SilentlyContinue) { throw 'Another game instance is running.' }
    $game = Get-Item -LiteralPath (Join-Path $win64 $gameExecutable)
    $testUser = [IO.Directory]::CreateDirectory((Join-Path $repo ('build/test-user-' + [guid]::NewGuid()))).FullName
    Start-Process -FilePath $game.FullName -WorkingDirectory $GameRoot -ArgumentList "-UserDir=`"$testUser`" -windowed -ResX=1280 -ResY=720 -NOINI"
    Write-Output "Fresh test user directory: $testUser"
    return
}
$downloads = Join-Path $repo 'build/downloads'
$toolchain = Join-Path $repo 'build/toolchain'
$source = Join-Path $repo 'build/ue4ss-source'
$release = Join-Path $downloads 'ue4ss'
$cmakeName = 'cmake-3.31.12-windows-x86_64'
$winlibsName = 'winlibs-x86_64-posix-seh-gcc-16.2.0-mingw-w64ucrt-14.0.0-r3.7z'
$ue4ss = Get-UE4SSDependency
$commit = '30afe5fff94a94c2313e220b2002059a080da9a0'

function Invoke-Checked([string]$Command, [string[]]$Arguments) {
    & $Command @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Command $($Arguments -join ' ') exited with code $LASTEXITCODE"
    }
}

function Expand-Dependency(
    [string]$Name, [string]$Url, [string]$Digest, [string]$Destination,
    [string[]]$TarOptions = @()
) {
    $archive = Join-Path $downloads $Name
    if (!(Test-Path -LiteralPath $archive -PathType Leaf)) {
        if ($Offline) { throw "Offline build requires cached dependency $archive" }
        $partial = "$archive.$([guid]::NewGuid()).part"
        try {
            Invoke-Checked curl.exe @('--fail', '--silent', '--show-error', '--location',
                '--retry', '2', '--connect-timeout', '20', '--output', $partial, $Url)
            if ((Get-FileHash -LiteralPath $partial).Hash -ne $Digest) {
                throw "Downloaded SHA-256 mismatch for $Name"
            }
            Move-Item -LiteralPath $partial -Destination $archive
        } finally {
            if (Test-Path -LiteralPath $partial) { Remove-Item -LiteralPath $partial }
        }
    } elseif ((Get-FileHash -LiteralPath $archive).Hash -ne $Digest) {
        throw "Cached SHA-256 mismatch. Remove $archive and rerun."
    }
    Write-Output "Verified $Name SHA-256 $Digest"
    New-Item -ItemType Directory -Force -Path $Destination | Out-Null
    $marker = Join-Path $Destination (".extracted-" + $Digest)
    if (Test-Path -LiteralPath $marker -PathType Leaf) { return }
    Invoke-Checked tar.exe (@('-xf', $archive, '-C', $Destination) + $TarOptions)
    [IO.File]::WriteAllText($marker, $Name)
}

New-Item -ItemType Directory -Force -Path $downloads | Out-Null
$github = 'https://github.com'
Expand-Dependency $ue4ss.archive $ue4ss.url $ue4ss.sha256 $release
Expand-Dependency "RE-UE4SS-$commit.tar.gz" "https://codeload.github.com/UE4SS-RE/RE-UE4SS/tar.gz/$commit" `
    '4e9e9c3a1b3918a6743a3a6d2879d35f2f28d3ed9418bc532b42981ae0e63eb1' $source `
    @('--strip-components', '3', "RE-UE4SS-$commit/deps/first/LuaRaw")
Expand-Dependency "$cmakeName.zip" "$github/Kitware/CMake/releases/download/v3.31.12/$cmakeName.zip" `
    '0c4baa40f28b3f8225eb3fdf6946c987b4fe901403b4eaf2fbbd9378100aaa0c' $toolchain
Expand-Dependency $winlibsName "$github/brechtsanders/winlibs_mingw/releases/download/16.2.0posix-23.1.3-14.0.0-ucrt-r3/$winlibsName" `
    'db014a73b71907c6c778fd1c938056cddcae9023f89f8dfff7783d9e45baf975' $toolchain

if ($CleanBuild) {
    foreach ($relative in @('build/bridge', 'build/roadkit', 'src/mcp-server/dist')) {
        $output = [IO.Path]::GetFullPath((Join-Path $repo $relative))
        Assert-PlainPath $output
        if (Test-Path -LiteralPath $output) {
            $resolved = (Resolve-Path -LiteralPath $output).ProviderPath
            if ($resolved -ne $output -or (Get-RelativeName $repo $resolved) -cne $relative) {
                throw "Unexpected build output path: $resolved"
            }
            Remove-Item -LiteralPath $resolved -Recurse -Force
        }
    }
}

$originalPath = $env:PATH
$originalLibraryPath = $env:LIBRARY_PATH
Push-Location -LiteralPath $repo
try {
    $env:PATH = "$toolchain/$cmakeName/bin;$toolchain/mingw64/bin;$originalPath"
    if ($toolchain -match '\s') {
        # GCC 16.2 splits its implicit default-manifest.o path at spaces.
        $lib = Join-Path $toolchain 'mingw64/x86_64-w64-mingw32/lib'
        $shortLib = (New-Object -ComObject Scripting.FileSystemObject).GetFolder($lib).ShortPath
        if ($shortLib -match '\s') {
            throw 'WinLibs requires a checkout path without spaces on volumes with 8.3 names disabled.'
        }
        $env:LIBRARY_PATH = (@($shortLib, $originalLibraryPath) | Where-Object { $_ }) -join ';'
    }
    $cmakeTools = $toolchain.Replace('\','/')
    $config = @('--fresh', '-G', 'MinGW Makefiles', '-DCMAKE_BUILD_TYPE=Release',
        "-DCMAKE_CXX_COMPILER=$cmakeTools/mingw64/bin/g++.exe")
    Invoke-Checked cmake.exe (@('-S', 'src/bridge', '-B', 'build/bridge') + $config +
        @('-DBUILD_TESTING=ON', "-DCMAKE_C_COMPILER=$cmakeTools/mingw64/bin/gcc.exe", "-DUE4SS_LUA_RAW=$source/LuaRaw"))
    Invoke-Checked cmake.exe @('--build', 'build/bridge', '--parallel', $Jobs)
    Invoke-Checked ctest.exe @('--test-dir', 'build/bridge', '--no-tests=error', '--output-on-failure')

    Invoke-Checked cmake.exe (@('-S', 'src/roadkit', '-B', 'build/roadkit') + $config +
        @('-DBUILD_TESTING=ON'))
    Invoke-Checked cmake.exe @('--build', 'build/roadkit', '--parallel', $Jobs)
    Invoke-Checked ctest.exe @('--test-dir', 'build/roadkit', '--no-tests=error', '--output-on-failure')

    Set-Location -LiteralPath (Join-Path $repo 'src/mcp-server')
    # The baseline lockfile contains mirror URLs. Keep its integrity pins and
    # fetch the same packages from npm's official registry.
    $npmArgs = @('ci', '--registry=https://registry.npmjs.org',
        '--replace-registry-host=always', '--no-fund', '--no-audit')
    if ($Offline) { $npmArgs += '--offline' }
    Invoke-Checked npm.cmd $npmArgs
    Invoke-Checked npm.cmd @('run', 'build')
    Invoke-Checked npm.cmd @('test')
} finally {
    $env:PATH = $originalPath
    $env:LIBRARY_PATH = $originalLibraryPath
    Pop-Location
}
