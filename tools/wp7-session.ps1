#Requires -Version 7.0
# Archived Phase 3 window and relay commands. Use tools/live/session.ps1 for a new game session.
param(
    [Parameter(Mandatory)][ValidateSet('idle','relay','new-map','survey-volcano','load-slot','template','pick-road','release-road','capture-tip','capture','validate','trial-enter','trial-run','trial-leave','close')][string]$Action,
    [int]$GamePid, [string]$UserDir, [string]$RelayName, [ValidateRange(1,7)][int]$Slot, [string]$BurstName,
    [switch]$UntilReceipt
)
$ErrorActionPreference = 'Stop'
$exe = 'F:\SteamLibrary\steamapps\common\ALIGNMENT_Demo\DSGame\Binaries\Win64\DSGame-Win64-Shipping.exe'
$games = @(Get-Process -Name DSGame-Win64-Shipping, DSGame -ErrorAction SilentlyContinue)
if ($Action -eq 'idle') {
    if ($games.Count -or [IO.Directory]::GetFiles('\\.\pipe\', 'alignment-bridge-v1').Count) {
        throw 'A game or bridge already exists.'
    }
    return
}
$base = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../build/wp7-runs'))
$session = Split-Path -Parent $UserDir
$devProfile = (Split-Path -Parent $base) -eq $session -and (Split-Path -Leaf $UserDir) -match '^test-user-[a-fA-F0-9-]{36}$'
if ($devProfile) {
    $session = $UserDir
    $base = Split-Path -Parent $UserDir
} elseif ((Split-Path -Parent $session) -ne $base -or (Split-Path -Leaf $session) -notmatch '^run-[a-zA-Z0-9]+$' -or
    (Split-Path -Leaf $UserDir) -notin @('user','edits-user','extras-user','reload-user')) { throw 'Invalid test user directory' }
foreach ($dir in @($base,$session,$UserDir)) {
    if ((Get-Item -LiteralPath $dir).Attributes -band [IO.FileAttributes]::ReparsePoint) {throw 'Redirected user directory'}
}
$game = Get-Process -Id $GamePid
if ($games.Count -ne 1 -or $game.Path -ne $exe -or $games[0].Id -ne $GamePid) {throw 'Unexpected game process'}
$cmd = (Get-CimInstance Win32_Process -Filter "ProcessId=$GamePid").CommandLine
if ($cmd -notmatch ('(?:^|\s)"?-UserDir="?' + [regex]::Escape($UserDir) + '"?(?:\s|$)') -or
    [regex]::Matches($cmd, '(?i)-UserDir=').Count -ne 1) {throw 'Process user directory does not match the new session'}

if ($Action -eq 'validate') { return }

Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class WP7Window {
    [StructLayout(LayoutKind.Sequential)] public struct Rect { public int l,t,r,b; }
    [StructLayout(LayoutKind.Sequential)] public struct Point { public int x,y; }
    [DllImport("user32")] public static extern bool GetClientRect(IntPtr h, out Rect r);
    [DllImport("user32")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32")] public static extern bool PrintWindow(IntPtr h, IntPtr dc, uint flags);
    [DllImport("user32")] public static extern bool ClientToScreen(IntPtr h, ref Point p);
    [DllImport("user32")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32")] private static extern bool BringWindowToTop(IntPtr h);
    [DllImport("user32")] private static extern bool AttachThreadInput(uint from, uint to, bool attach);
    [DllImport("kernel32")] private static extern uint GetCurrentThreadId();
    [DllImport("user32")] public static extern void SwitchToThisWindow(IntPtr h, bool altTab);
    [DllImport("user32")] public static extern bool IsIconic(IntPtr h);
    [DllImport("user32")] public static extern bool ShowWindowAsync(IntPtr h, int command);
    [DllImport("user32")] public static extern bool PostMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);
    [DllImport("user32")] public static extern bool SetProcessDPIAware();

    public static void ActivateGame(IntPtr game) {
        if (SetForegroundWindow(game)) return;
        uint caller = GetCurrentThreadId();
        uint foreground = GetWindowThreadProcessId(GetForegroundWindow(), out _);
        bool attached = foreground != 0 && foreground != caller && AttachThreadInput(caller, foreground, true);
        try {
            BringWindowToTop(game);
            SetForegroundWindow(game);
        } finally {
            if (attached) AttachThreadInput(caller, foreground, false);
        }
    }
}
'@
if ($Action -eq 'relay') {
    if ($RelayName -notmatch '^alignment-wp7-[a-f0-9-]{36}$') {throw 'Invalid session pipe name'}
    Add-Type -Path (Join-Path $PSScriptRoot 'Wp7Relay.cs')
    [void][Wp7Relay]::Run($RelayName,'alignment-bridge-v1',$game).GetAwaiter().GetResult()
    return
}

[void][WP7Window]::SetProcessDPIAware()
$h = $game.MainWindowHandle
$r = [WP7Window+Rect]::new()
if (!$h -or ![WP7Window]::GetClientRect($h,[ref]$r) -or $r.r -le 0 -or $r.b -le 0) {throw 'No game window'}
function Click-Game([double]$X,[double]$Y,[switch]$Right) {
    if ([WP7Window]::GetForegroundWindow() -ne $h) {
        [uint32]$owner = 0
        if ($game.HasExited -or ![WP7Window]::GetWindowThreadProcessId($h,[ref]$owner) -or $owner -ne $GamePid) {
            throw 'Game window changed owner'
        }
        if ([WP7Window]::IsIconic($h)) { [void][WP7Window]::ShowWindowAsync($h,9) }
        [WP7Window]::ActivateGame($h)
        if ([WP7Window]::GetForegroundWindow() -ne $h) { [WP7Window]::SwitchToThisWindow($h,$true) }
        $activation = [Diagnostics.Stopwatch]::StartNew()
        while (!$game.HasExited -and [WP7Window]::GetForegroundWindow() -ne $h -and $activation.ElapsedMilliseconds -lt 3000) {
            Start-Sleep -Milliseconds 100
        }
    }
    if ($game.HasExited -or [WP7Window]::GetForegroundWindow() -ne $h) {
        [uint32]$foregroundPid = 0
        [void][WP7Window]::GetWindowThreadProcessId([WP7Window]::GetForegroundWindow(),[ref]$foregroundPid)
        throw "Game window is not in foreground (foreground PID $foregroundPid, game PID $GamePid)"
    }
    $p = [WP7Window+Point]::new()
    $p.x = [int]($X*$r.r)
    $p.y = [int]($Y*$r.b)
    $packed = $p.x + ($p.y -shl 16)
    if (![WP7Window]::ClientToScreen($h,[ref]$p) -or ![WP7Window]::SetCursorPos($p.x,$p.y)) {throw 'Cannot position cursor'}
    Start-Sleep -Milliseconds 350
    $sequence = if ($Right) { @(512,516,517) } else { @(512,513,514) }
    foreach ($msg in $sequence) {
        $buttons = if ($msg -eq 513) { 1 } elseif ($msg -eq 516) { 2 } else { 0 }
        if ($game.HasExited -or [WP7Window]::GetForegroundWindow() -ne $h -or
            ![WP7Window]::PostMessage($h,$msg,$buttons,$packed)) {throw 'Game window changed'}
        Start-Sleep -Milliseconds 120
    }
}
function Save-Window([string]$label,[string]$folder=$session,[switch]$CheckFreeBuild,[switch]$CheckVolcano,[switch]$CheckTrialConfirm,[switch]$CheckTrialResult) {
    [uint32]$owner = 0
    if ($game.HasExited -or ![WP7Window]::GetWindowThreadProcessId($h,[ref]$owner) -or $owner -ne $GamePid) {throw 'Capture window changed owner'}
    Add-Type -AssemblyName System.Drawing
    $bitmap = [Drawing.Bitmap]::new($r.r,$r.b)
    try {
        $graphics = [Drawing.Graphics]::FromImage($bitmap)
        $dc = $graphics.GetHdc()
        try {if (![WP7Window]::PrintWindow($h,$dc,3)) {throw 'PrintWindow failed'}}
        finally {$graphics.ReleaseHdc($dc); $graphics.Dispose()}
        $bitmap.Save((Join-Path $folder "$label-$([DateTime]::UtcNow.Ticks).jpg"),[Drawing.Imaging.ImageFormat]::Jpeg)
        if ($CheckTrialConfirm) {
            $yes = $bitmap.GetPixel([int]($r.r * .448),[int]($r.b * .57))
            $no = $bitmap.GetPixel([int]($r.r * .553),[int]($r.b * .57))
            return ($yes.R -gt 205 -and $yes.G -gt 145 -and $yes.B -lt 50 -and
                $no.R -gt 190 -and [math]::Abs([int]$no.R - $no.B) -lt 12)
        }
        if ($CheckTrialResult) {
            foreach ($x in .575,.615) {
                $pixel = $bitmap.GetPixel([int]($r.r * $x),[int]($r.b * .876))
                if ($pixel.R -lt 225 -or $pixel.G -lt 185 -or $pixel.B -gt 65) { return $false }
            }
            return $true
        }
        if ($CheckFreeBuild) {
            # MapLevel05 Free Build is blue. The title screen can put Exit in that area.
            $mapColor = $bitmap.GetPixel([int]($r.r * .20),[int]($r.b * .652))
            $buttonColor = $bitmap.GetPixel([int]($r.r * .902),[int]($r.b * .812))
            return ($mapColor.R -gt 210 -and $mapColor.G -gt 155 -and $mapColor.B -lt 65 -and
                $buttonColor.B -gt 205 -and $buttonColor.G -gt 145 -and $buttonColor.B -gt ($buttonColor.R + 65))
        }
        if ($CheckVolcano) {
            $row = $bitmap.GetPixel([int]($r.r * .28),[int]($r.b * .704))
            $button = $bitmap.GetPixel([int]($r.r * .902),[int]($r.b * .812))
            return ($row.R -gt 210 -and $row.G -gt 155 -and $row.B -lt 65 -and
                (($button.R -gt 225 -and $button.G -gt 180 -and $button.B -lt 90) -or
                ($button.B -gt 205 -and $button.G -gt 145 -and $button.B -gt ($button.R + 65))))
        }
    } finally {$bitmap.Dispose()}
}
switch ($Action) {
    'trial-run' {
        if ([WP7Window]::GetForegroundWindow() -ne $h) { throw 'Owned game is not in foreground' }
        if (![WP7Window]::PostMessage($h,256,79,0x00180001)) { throw 'O key down failed' }
        Start-Sleep -Milliseconds 150
        if (![WP7Window]::PostMessage($h,257,79,([int64]0xC0180001L))) { throw 'O key up failed' }
        Save-Window 'trial-run'
    }
    'trial-enter' {
        if (!(Save-Window 'trial-entry-state' -CheckTrialConfirm)) {
            Click-Game .981 .982
            Start-Sleep -Seconds 2
            if (!(Save-Window 'trial-placement' -CheckTrialConfirm)) {
                Click-Game .301 .614
                Start-Sleep -Seconds 3
            }
        }
        for ($i=0; $i -lt 2; $i++) {
            $visible = Save-Window 'trial-confirm' -CheckTrialConfirm
            if (!$visible -and $i -eq 0) { throw 'Vehicle placement confirmation missing' }
            if (!$visible) { break }
            if ($i -eq 0) { Click-Game .440 .566 } else { Click-Game .451 .570 }
            Start-Sleep -Seconds 5
        }
        # The game can retain the confirmation image while streaming the drive world.
        for ($i=0; $i -lt 10; $i++) {
            if (!(Save-Window 'trial-entered' -CheckTrialConfirm)) { return }
            Start-Sleep -Seconds 2
        }
        throw 'Vehicle placement dialog remains open'
    }
    'trial-leave' {
        if (!(Save-Window 'trial-before-return' -CheckTrialResult)) {
            [uint32]$owner = 0
            if (![WP7Window]::GetWindowThreadProcessId($h,[ref]$owner) -or $owner -ne $GamePid -or
                [WP7Window]::GetForegroundWindow() -ne $h) { throw 'Owned game is not in foreground' }
            # WP1 observed B / ExitVehicle followed by the yellow redesign action.
            if (![WP7Window]::PostMessage($h,256,66,0x00300001)) { throw 'B key down failed' }
            Start-Sleep -Milliseconds 150
            if (![WP7Window]::PostMessage($h,257,66,([int64]0xC0300001L))) { throw 'B key up failed' }
        }
        $visible = $false
        for ($i=0; $i -lt 6 -and !$visible; $i++) {
            Start-Sleep -Seconds 1
            $visible = Save-Window 'trial-result' -CheckTrialResult
        }
        if (!$visible) { throw 'Native redesign action missing' }
        Click-Game .575 .876
        Start-Sleep -Seconds 2
    }
    {$_ -in 'new-map','survey-volcano'} {
        # Native menu status precedes the end of the title button slide-in animation.
        Start-Sleep -Seconds 4
        Save-Window 'menu'
        Click-Game .806 .466
        Start-Sleep -Seconds 2
        Save-Window 'maps'
        $volcano = $Action -eq 'survey-volcano'
        if ($volcano) { Click-Game .242 .704 } else { Click-Game .242 .639 }
        Start-Sleep -Seconds 1
        if (!(Save-Window 'map-selection' -CheckFreeBuild:(!$volcano) -CheckVolcano:$volcano)) {
            throw 'Selected map and its launch button are not visible'
        }
        Click-Game .875 .804
        Start-Sleep -Seconds 3
    }
    'load-slot' {
        if ((Split-Path -Leaf $UserDir) -eq 'user' -or !$PSBoundParameters.ContainsKey('Slot')) {
            throw 'Loading requires a staged reload profile and an explicit manual slot'
        }
        Click-Game .984 .021
        Start-Sleep -Seconds 1
        Click-Game .51 .389
        Start-Sleep -Seconds 2
        Save-Window 'load-slots'
        # Manual_1 is displayed below the three automatic slots.
        $rowY = .337 + ($Slot - 1) * .0585
        Click-Game .500 $rowY
        Start-Sleep -Milliseconds 600
        Save-Window 'selected-slot'
        Click-Game .651 $rowY
        Start-Sleep -Seconds 4
    }
    'pick-road' {
        Save-Window 'before-pick'
        Click-Game .5 .5
        Start-Sleep -Milliseconds 500
        Save-Window 'after-pick'
    }
    'release-road' {
        Click-Game .5 .5 -Right
        Start-Sleep -Milliseconds 500
    }
    'template' {
        Click-Game .444 .98
        Start-Sleep -Seconds 1
        Click-Game .603 .81
        Start-Sleep -Seconds 1
        Save-Window 'template'
    }
    'capture-tip' {
        if ($BurstName -notmatch '^tip-[a-f0-9-]{36}$') {throw 'Invalid capture label'}
        $folder = (New-Item -ItemType Directory -Path (Join-Path $session $BurstName)).FullName
        if ($game.HasExited) {throw 'Owned game exited before capture'}
        Save-Window 'frame' $folder
        [Console]::WriteLine("READY $GamePid")
        [Console]::Out.Flush()
        $clock = [Diagnostics.Stopwatch]::StartNew()
        $limit = if ($UntilReceipt) { 90000 } else { 6000 }
        for ($due=250; $due -le $limit; $due+=250) {
            if ($UntilReceipt -and (Test-Path -LiteralPath (Join-Path $folder 'capture.done'))) { break }
            $delay = $due - $clock.ElapsedMilliseconds
            if ($delay -lt 0) {continue}
            Start-Sleep -Milliseconds $delay
            if ($game.HasExited) {throw 'Owned game exited during capture'}
            Save-Window 'frame' $folder
        }
    }
    'capture' { Save-Window 'game' }
    'close' { if (!$game.CloseMainWindow()) {throw 'Cannot close the owned game window'} }
}
