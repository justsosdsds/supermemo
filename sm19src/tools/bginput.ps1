<#
.SYNOPSIS
  Post keyboard/mouse messages to a window WITHOUT stealing foreground focus.

.DESCRIPTION
  Problem: multiple agents calling SetForegroundWindow + SendKeys fight
  over the foreground and every experiment breaks.

  Solution: PostMessage directly to the target hwnd. No focus change.

  SuperMemo 19 window structure (verified):
    TApplication    "EXTEST (SuperMemo 19: c:\supermemo\systems\)"   shell
    TElWind         "AAA first paragraph ..."                       element body (receives keys)
    TContents       "EXTEST"                                        Contents panel
    TStatBar        ""                                              status bar
    TMsgDialog / TElDialog                                          dialogs
    TProgressBox    "Collecting retention data"                     modal progress

  Notes:
  - Keys must go to TElWind, not TApplication (verified).
  - Dialogs are separate top-level windows; select them by class/title.
  - A drag needs LBUTTONDOWN, then MOUSEMOVE, then LBUTTONUP.

  NOTE: this file is intentionally pure ASCII. PowerShell 5.1 reads
  BOM-less UTF-8 as CP936 and mangles non-ASCII text.

.EXAMPLE
  .\bginput.ps1 -Pid 1234 -Action list

.EXAMPLE
  .\bginput.ps1 -Pid 1234 -Action keys -Target TElWind -Keys "Next,Next,Next"

.EXAMPLE
  .\bginput.ps1 -Pid 1234 -Action click -Target TElWind -X 100 -Y 50

.EXAMPLE
  .\bginput.ps1 -Pid 1234 -Action drag -Target TElWind -X 100 -Y 50 -X2 300 -Y2 50
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][int]$TargetPid,
    [Parameter(Mandatory=$true)]
    [ValidateSet('list','keys','click','drag','close','find')]
    [string]$Action,

    [string]$Target = '',
    [string]$Keys = '',
    [int]$X = 0, [int]$Y = 0,
    [int]$X2 = 0, [int]$Y2 = 0,
    [int]$HoldMs = 60,
    [int]$GapMs = 120
)

$ErrorActionPreference = 'Stop'

Add-Type -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr lp);
[DllImport("user32.dll")] public static extern int GetWindowThreadProcessId(IntPtr h, out uint pid);
[DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr h, System.Text.StringBuilder s, int n);
[DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, System.Text.StringBuilder s, int n);
[DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
[DllImport("user32.dll")] public static extern bool IsWindowEnabled(IntPtr h);
[DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint msg, IntPtr wp, IntPtr lp);
[DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
[StructLayout(LayoutKind.Sequential)] public struct RECT { public int L,T,R,B; }
public delegate bool EnumProc(IntPtr h, IntPtr lp);
'@ -Name BgIn -Namespace N -PassThru | Out-Null

$VK = @{
    'Back'=8; 'Tab'=9; 'Return'=13; 'Enter'=13; 'Shift'=16; 'Control'=17; 'Ctrl'=17; 'Alt'=18;
    'Escape'=27; 'Esc'=27; 'Space'=32; 'Prior'=33; 'PageUp'=33; 'Next'=34; 'PageDown'=34;
    'End'=35; 'Home'=36; 'Left'=37; 'Up'=38; 'Right'=39; 'Down'=40;
    'Insert'=45; 'Ins'=45; 'Delete'=46; 'Del'=46;
    '0'=48;'1'=49;'2'=50;'3'=51;'4'=52;'5'=53;'6'=54;'7'=55;'8'=56;'9'=57;
    'A'=65;'B'=66;'C'=67;'D'=68;'E'=69;'F'=70;'G'=71;'H'=72;'I'=73;'J'=74;
    'K'=75;'L'=76;'M'=77;'N'=78;'O'=79;'P'=80;'Q'=81;'R'=82;'S'=83;'T'=84;
    'U'=85;'V'=86;'W'=87;'X'=88;'Y'=89;'Z'=90;
    'F1'=112;'F2'=113;'F3'=114;'F4'=115;'F5'=116;'F6'=117;'F7'=118;'F8'=119;
    'F9'=120;'F10'=121;'F11'=122;'F12'=123
}

$WM_KEYDOWN     = 0x0100
$WM_KEYUP       = 0x0101
$WM_LBUTTONDOWN = 0x0201
$WM_LBUTTONUP   = 0x0202
$WM_MOUSEMOVE   = 0x0200
$WM_CLOSE       = 0x0010
$MK_LBUTTON     = 0x0001

function Get-Windows([int]$procId) {
    $out = New-Object System.Collections.ArrayList
    $cb = [N.BgIn+EnumProc]{
        param($h, $lp)
        $p = [uint32]0
        [N.BgIn]::GetWindowThreadProcessId($h, [ref]$p) | Out-Null
        if ($p -eq [uint32]$procId -and [N.BgIn]::IsWindowVisible($h)) {
            $sb = New-Object System.Text.StringBuilder 512
            [N.BgIn]::GetWindowTextW($h, $sb, 512) | Out-Null
            $cn = New-Object System.Text.StringBuilder 256
            [N.BgIn]::GetClassNameW($h, $cn, 256) | Out-Null
            $r = New-Object N.BgIn+RECT
            [N.BgIn]::GetWindowRect($h, [ref]$r) | Out-Null
            [void]$out.Add([PSCustomObject]@{
                Hwnd = $h; Title = $sb.ToString(); Class = $cn.ToString()
                W = ($r.R - $r.L); H = ($r.B - $r.T)
                Enabled = [N.BgIn]::IsWindowEnabled($h)
            })
        }
        return $true
    }
    [N.BgIn]::EnumWindows($cb, [IntPtr]::Zero) | Out-Null
    return $out
}

function Resolve-Target($wins, [string]$spec) {
    if (-not $spec) {
        $w = $wins | Where-Object { $_.Class -eq 'TElWind' } | Select-Object -First 1
        if ($w) { return $w }
        return ($wins | Where-Object { $_.W -gt 200 -and $_.H -gt 100 } | Select-Object -First 1)
    }
    $w = $wins | Where-Object { $_.Class -eq $spec } | Select-Object -First 1
    if ($w) { return $w }
    return ($wins | Where-Object { $_.Title -like "*$spec*" } | Select-Object -First 1)
}

$wins = Get-Windows $TargetPid

switch ($Action) {
    'list' {
        Write-Host "PID $TargetPid visible windows ($($wins.Count)):"
        $wins | Format-Table -AutoSize @{L='hwnd';E={'0x{0:x8}' -f $_.Hwnd.ToInt64()}},
                                       Class, @{L='Size';E={"$($_.W)x$($_.H)"}}, Enabled, Title
    }
    'find' {
        $w = Resolve-Target $wins $Target
        if ($w) { $w | Format-List; exit 0 }
        else { Write-Host "target window '$Target' not found" -ForegroundColor Red; exit 1 }
    }
    'keys' {
        $w = Resolve-Target $wins $Target
        if (-not $w) { Write-Host "target window '$Target' not found" -ForegroundColor Red; exit 1 }
        Write-Host "posting keys to 0x$($w.Hwnd.ToString('x')) [$($w.Class)] '$($w.Title)'"
        foreach ($k in ($Keys -split ',')) {
            $k = $k.Trim()
            if (-not $k) { continue }
            $vk = $VK[$k]
            if (-not $vk) {
                if ($k.Length -eq 1) { $vk = [int][char]$k.ToUpper() }
                else { Write-Host "  unknown key '$k', skipped" -ForegroundColor Yellow; continue }
            }
            [N.BgIn]::PostMessageW($w.Hwnd, $WM_KEYDOWN, [IntPtr]$vk, [IntPtr]0) | Out-Null
            Start-Sleep -Milliseconds $HoldMs
            [N.BgIn]::PostMessageW($w.Hwnd, $WM_KEYUP, [IntPtr]$vk, [IntPtr]0) | Out-Null
            Start-Sleep -Milliseconds $GapMs
            Write-Host "  $k (VK=$vk)"
        }
    }
    'click' {
        $w = Resolve-Target $wins $Target
        if (-not $w) { Write-Host "target window '$Target' not found" -ForegroundColor Red; exit 1 }
        $lp = [IntPtr](($Y -shl 16) -bor ($X -band 0xFFFF))
        [N.BgIn]::PostMessageW($w.Hwnd, $WM_LBUTTONDOWN, [IntPtr]$MK_LBUTTON, $lp) | Out-Null
        Start-Sleep -Milliseconds $HoldMs
        [N.BgIn]::PostMessageW($w.Hwnd, $WM_LBUTTONUP, [IntPtr]0, $lp) | Out-Null
        Write-Host "clicked [$($w.Class)] at ($X,$Y)"
    }
    'drag' {
        $w = Resolve-Target $wins $Target
        if (-not $w) { Write-Host "target window '$Target' not found" -ForegroundColor Red; exit 1 }
        $lp1 = [IntPtr](($Y  -shl 16) -bor ($X  -band 0xFFFF))
        $lp2 = [IntPtr](($Y2 -shl 16) -bor ($X2 -band 0xFFFF))
        [N.BgIn]::PostMessageW($w.Hwnd, $WM_LBUTTONDOWN, [IntPtr]$MK_LBUTTON, $lp1) | Out-Null
        Start-Sleep -Milliseconds 80
        [N.BgIn]::PostMessageW($w.Hwnd, $WM_MOUSEMOVE, [IntPtr]$MK_LBUTTON, $lp2) | Out-Null
        Start-Sleep -Milliseconds 80
        [N.BgIn]::PostMessageW($w.Hwnd, $WM_LBUTTONUP, [IntPtr]0, $lp2) | Out-Null
        Write-Host "dragged [$($w.Class)] ($X,$Y) -> ($X2,$Y2)"
    }
    'close' {
        $w = Resolve-Target $wins $Target
        if ($w) {
            [N.BgIn]::PostMessageW($w.Hwnd, $WM_CLOSE, [IntPtr]0, [IntPtr]0) | Out-Null
            Write-Host "close requested for [$($w.Class)]"
        }
    }
}
