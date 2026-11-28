#Requires -Version 7.0
param([Parameter(Mandatory)][ValidateSet('start','close')][string]$Action)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$sessionFile = Join-Path $repo 'build/wp2-session.json'
$helper = Join-Path $PSScriptRoot 'wp7-session.ps1'

if ($Action -eq 'close') {
    $session = Get-Content -LiteralPath $sessionFile -Raw | ConvertFrom-Json
    $game = Get-Process -Id $session.pid -ErrorAction SilentlyContinue
    if ($game) {
        & $helper -Action close -GamePid $game.Id -UserDir $session.userDir
        if (!$game.WaitForExit(30000)) { throw 'Isolated game did not close' }
    }
    $relayProcess = Get-CimInstance Win32_Process -Filter "ProcessId=$($session.relayPid)"
    if ($relayProcess -and $relayProcess.CommandLine -match ('-RelayName\s+' + [regex]::Escape($session.relay) + '(?:\s|$)')) {
        $relay = Get-Process -Id $session.relayPid -ErrorAction SilentlyContinue
        if ($relay -and !$relay.WaitForExit(10000)) { throw 'Isolated relay did not close' }
    }
    & $helper -Action idle
    return
}

& $helper -Action idle
$started = & (Join-Path $PSScriptRoot dev-env.ps1) -StartGame
if ($started -notmatch '^Fresh test user directory: (.+)$') { throw 'Expected fresh dev-env profile' }
$userDir = $Matches[1]
$game = Get-Process -Name DSGame-Win64-Shipping
$relay = 'alignment-wp7-' + [guid]::NewGuid()
$relayArgs = "-NoProfile -File `"$helper`" -Action relay -GamePid $($game.Id) -UserDir `"$userDir`" -RelayName $relay"
$out = Join-Path $userDir relay.out
$err = Join-Path $userDir relay.err
$process = Start-Process pwsh -PassThru -WindowStyle Hidden -ArgumentList $relayArgs -RedirectStandardOutput $out -RedirectStandardError $err
@{userDir=$userDir; pid=$game.Id; relay=$relay; relayPid=$process.Id} | ConvertTo-Json | Set-Content -LiteralPath $sessionFile
$deadline = [datetime]::UtcNow.AddSeconds(90)
do {
    if ($process.HasExited -or $game.HasExited -or [datetime]::UtcNow -gt $deadline) {
        throw "Isolated game or relay unavailable. See $err"
    }
    Start-Sleep -Milliseconds 450
} until ((Select-String -LiteralPath $out -SimpleMatch "READY $($game.Id)" -Quiet) -and
         (Test-Path -LiteralPath (Join-Path $userDir 'Saved/DSRecord/Mission')))
