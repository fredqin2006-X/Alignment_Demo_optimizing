param(
    [Parameter(Mandatory)][string]$Root
)
$ErrorActionPreference = 'Stop'
$win64 = (Resolve-Path -LiteralPath (Join-Path $Root 'DSGame/Binaries/Win64')).ProviderPath
$game = Join-Path $win64 'DSGame-Win64-Shipping.exe'
if (!(Test-Path -LiteralPath $game -PathType Leaf)) { throw 'ALIGNMENT Shipping executable not found.' }
if (Get-Process DSGame-Win64-Shipping -ErrorAction SilentlyContinue | Where-Object Path -eq $game) {
    throw 'Close the selected game instance before uninstalling.'
}
$hostDir = Join-Path $win64 'ue4ss'
$loader = Join-Path $win64 'dwmapi.dll'
$marker = Join-Path $hostDir '.alignment-bridge-owned'
if (!(Test-Path -LiteralPath $marker -PathType Leaf)) {
    if ((Test-Path -LiteralPath $hostDir) -or (Test-Path -LiteralPath $loader)) { throw 'Existing files have no AlignmentBridge ownership marker.' }
    Write-Output 'AlignmentBridge already uninstalled.'
    exit 0
}
if ((Get-Content -Raw -LiteralPath $marker).Trim() -ne 'AlignmentBridge 0.1.0' -or
    (Get-Item -LiteralPath $hostDir).Attributes.HasFlag([IO.FileAttributes]::ReparsePoint) -or
    (Resolve-Path -LiteralPath $hostDir).ProviderPath -ne $hostDir) {
    throw 'Invalid AlignmentBridge ownership directory.'
}
if (Test-Path -LiteralPath $loader -PathType Leaf) { Remove-Item -LiteralPath $loader -Force }
Remove-Item -LiteralPath $hostDir -Recurse -Force
Write-Output 'Uninstalled AlignmentBridge.'
