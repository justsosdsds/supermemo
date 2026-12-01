param(
  [Parameter(Mandatory=$true)][string]$Collection,
  [Parameter(Mandatory=$true)][string]$OutPrefix,
  [string]$Actions = 'shot',
  [int]$CloseWaitSec = 75,
  [int]$StartupSec = 45
)
# ============================================================================
# Launch the ORIGINAL SuperMemo 19 (C:\supermemo\sm19.exe) on an isolated copy,
# do a sequence of read-only observations, then close it CLEANLY (WM_CLOSE,
# never Kill) so that info\ElementInfo.dat is flushed.
#
# This file is derived from sm19src\tools\shot_orig.ps1: the SAFETY GUARDS are
# copied verbatim.  The one deliberate difference is the exit path: shot_orig
# kills the process (fine for screenshots, useless for byte-level readback
# because the original only writes ElementInfo.dat on a normal close).
#
# Actions (comma separated):
#   shot            full screen + element window screenshots
#   contents        show + screenshot the Contents window
#   params          focus element window, Ctrl+Shift+P, dump every child
#                   control of TElParamDlg (class/text/rect), screenshot, Cancel
#   priority        focus element window, Alt+P, dump TPriorityDlg children
#   keys:<chord>    send a real keyboard chord, e.g. keys:ctrl+shift+p
#   click:<x>,<y>   real left click at element-window client coords
#   rclick:<x>,<y>  real right click at element-window client coords
#   rawwins         list every top-level + child window with rects
#   wait:<sec>      sleep
#
# NOTE: this file is intentionally pure ASCII (PowerShell 5.1 reads BOM-less
# UTF-8 as CP936 and mangles non-ASCII text).
# ============================================================================

$ErrorActionPreference = 'Stop'

$collectionFull = [System.IO.Path]::GetFullPath($Collection).TrimEnd('\')
if (-not (Test-Path -LiteralPath $collectionFull -PathType Container)) {
  throw "SAFETY: collection folder does not exist: $collectionFull"
}

$parentDir = Split-Path $collectionFull -Parent
$leafName  = Split-Path $collectionFull -Leaf

# ---- GUARD: name collision with a REGISTERED collection ---------------------
$registeredNames = @()
$sysDir = 'C:\supermemo\systems'
if (Test-Path -LiteralPath $sysDir) {
  $registeredNames = @(Get-ChildItem -LiteralPath $sysDir -Filter '*.Kno' -File -ErrorAction SilentlyContinue |
                       ForEach-Object { $_.BaseName })
}
$iniPath = 'C:\supermemo\bin\supermemo.ini'
if (Test-Path -LiteralPath $iniPath) {
  $txt = [System.IO.File]::ReadAllText($iniPath)
  foreach ($m in [regex]::Matches($txt, '(?im)^\s*(?:Collection|System\d*)\s*=\s*(.+?)\s*$')) {
    $v = [System.IO.Path]::GetFileNameWithoutExtension($m.Groups[1].Value.Trim())
    if ($v) { $registeredNames += $v }
  }
}
$collision = $registeredNames | Where-Object { $_ -and ($_ -ieq $leafName) } | Select-Object -First 1
if ($collision) {
  throw ("SAFETY: copy basename '$leafName' collides with the REGISTERED collection '$collision'. " +
         "SuperMemo would open the registered one. Use a unique name.")
}

if (-not (Test-Path -LiteralPath (Join-Path $collectionFull 'info\ElementInfo.dat'))) {
  throw "SAFETY: '$collectionFull' does not look like a collection (info\ElementInfo.dat missing)"
}

$forbidden = [System.IO.Path]::GetFullPath('C:\supermemo\systems').TrimEnd('\')
if ($collectionFull.StartsWith($forbidden, [System.StringComparison]::OrdinalIgnoreCase)) {
  throw "SAFETY: refusing to open an ORIGINAL collection ($collectionFull). Copy it somewhere else first."
}

# ---- GUARD: fingerprint the pristine originals ------------------------------
$sysFingerprint = @{}
if (Test-Path -LiteralPath $sysDir) {
  Get-ChildItem -LiteralPath $sysDir -File -Recurse -ErrorAction SilentlyContinue | ForEach-Object {
    $sysFingerprint[$_.FullName] = @{ Len = $_.Length; MTime = $_.LastWriteTimeUtc }
  }
}

$logPath = $OutPrefix + '.log'
if (Test-Path $logPath) { Remove-Item $logPath -Force }
function Log([string]$s) {
  $line = ('[{0}] {1}' -f (Get-Date).ToString('HH:mm:ss'), $s)
  Add-Content -LiteralPath $logPath -Value $line -Encoding UTF8
  Write-Host $line
}
Log "collection=$collectionFull out=$OutPrefix actions=$Actions"

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms

$cs = @'
using System;
using System.Text;
using System.Runtime.InteropServices;
public class W32O {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L,T,R,B; }
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr p, EnumProc cb, IntPtr l);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
  [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint msg, IntPtr wp, IntPtr lp);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint flags, uint dx, uint dy, uint data, IntPtr extra);
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, IntPtr extra);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr SetActiveWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint idAttach, uint idAttachTo, bool fAttach);
  [DllImport("user32.dll")] public static extern IntPtr GetParent(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr SendMessageW(IntPtr h, uint msg, IntPtr wp, IntPtr lp);
  [DllImport("user32.dll")] public static extern IntPtr GetMenu(IntPtr h);
  [DllImport("user32.dll")] public static extern int GetMenuItemCount(IntPtr hm);
  [DllImport("user32.dll")] public static extern bool GetMenuItemRect(IntPtr h, IntPtr hm, int item, out RECT r);
  [DllImport("user32.dll")] public static extern bool IsWindowEnabled(IntPtr h);
}
'@
Add-Type -TypeDefinition $cs

function GetWinText([IntPtr]$h) {
  $sb = New-Object System.Text.StringBuilder 4096
  [void][W32O]::GetWindowTextW($h, $sb, 4096)
  $sb.ToString()
}
function GetWinClass([IntPtr]$h) {
  $sb = New-Object System.Text.StringBuilder 256
  [void][W32O]::GetClassNameW($h, $sb, 256)
  $sb.ToString()
}
function GetWinRect([IntPtr]$h) {
  $r = New-Object W32O+RECT
  [void][W32O]::GetWindowRect($h, [ref]$r)
  $r
}
function GetAppWindows([int]$procId) {
  $script:found = New-Object System.Collections.ArrayList
  $target = [uint32]$procId
  $cb = [W32O+EnumProc]{
    param($w, $l)
    $pp = 0
    [void][W32O]::GetWindowThreadProcessId($w, [ref]$pp)
    if ($pp -eq $target) {
      [void]$script:found.Add([pscustomobject]@{
        H = $w; Cls = (GetWinClass $w); Txt = (GetWinText $w); Vis = [W32O]::IsWindowVisible($w)
      })
    }
    return $true
  }
  [void][W32O]::EnumWindows($cb, [IntPtr]::Zero)
  $script:found
}
function GetChildren([IntPtr]$h) {
  $script:kids = New-Object System.Collections.ArrayList
  $cb = [W32O+EnumProc]{
    param($w, $l)
    $r = GetWinRect $w
    [void]$script:kids.Add([pscustomobject]@{
      H = $w; Cls = (GetWinClass $w); Txt = (GetWinText $w)
      L = $r.L; T = $r.T; W = ($r.R - $r.L); Hh = ($r.B - $r.T)
      Par = [W32O]::GetParent($w); Vis = [W32O]::IsWindowVisible($w)
    })
    return $true
  }
  [void][W32O]::EnumChildWindows($h, $cb, [IntPtr]::Zero)
  $script:kids
}
function ClickAt([int]$x, [int]$y, [string]$btn = 'left') {
  [void][W32O]::SetCursorPos($x, $y)
  Start-Sleep -Milliseconds 220
  if ($btn -eq 'right') {
    [void][W32O]::mouse_event(0x0008, 0, 0, 0, [IntPtr]::Zero)   # RIGHTDOWN
    Start-Sleep -Milliseconds 90
    [void][W32O]::mouse_event(0x0010, 0, 0, 0, [IntPtr]::Zero)   # RIGHTUP
  } else {
    [void][W32O]::mouse_event(0x0002, 0, 0, 0, [IntPtr]::Zero)   # LEFTDOWN
    Start-Sleep -Milliseconds 80
    [void][W32O]::mouse_event(0x0004, 0, 0, 0, [IntPtr]::Zero)   # LEFTUP
  }
}
function SaveRect([int]$x, [int]$y, [int]$w, [int]$h, [string]$out) {
  if ($w -le 0 -or $h -le 0) { Log "  empty rect for $out"; return }
  $bmp = New-Object System.Drawing.Bitmap $w, $h
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($x, $y, 0, 0, (New-Object System.Drawing.Size $w, $h))
  $bmp.Save($out, [System.Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose(); $bmp.Dispose()
  Log "  saved=$out ${w}x${h}"
}
function SaveWin([IntPtr]$h, [string]$out) {
  $r = GetWinRect $h
  [void][W32O]::SetForegroundWindow($h)
  Start-Sleep -Milliseconds 800
  SaveRect $r.L $r.T ($r.R - $r.L) ($r.B - $r.T) $out
}
function SaveScreen([string]$out) {
  $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
  SaveRect $b.X $b.Y $b.Width $b.Height $out
}
# real keyboard: press modifiers, tap key, release
$VK = @{ 'ctrl'=0x11; 'shift'=0x10; 'alt'=0x12; 'esc'=0x1B; 'enter'=0x0D; 'tab'=0x09;
         'p'=0x50; 'l'=0x4C; 'a'=0x41; 'b'=0x42; 'c'=0x43; 'd'=0x44; 'h'=0x48; 'i'=0x49;
         'n'=0x4E; 'o'=0x4F; 'r'=0x52; 's'=0x53; 't'=0x54; 'u'=0x55; 'w'=0x57; 'x'=0x58 }
function SendChord([string]$chord) {
  $parts = @($chord.ToLower() -split '\+')
  $key = $VK[$parts[-1]]
  if (-not $key) { Log "  unknown key in chord '$chord'"; return }
  $mods = @()
  foreach ($p in $parts[0..($parts.Length-2)]) { if ($VK[$p]) { $mods += $VK[$p] } }
  foreach ($m in $mods) { [W32O]::keybd_event([byte]$m, 0, 0, [IntPtr]::Zero); Start-Sleep -Milliseconds 60 }
  Start-Sleep -Milliseconds 80
  [W32O]::keybd_event([byte]$key, 0, 0, [IntPtr]::Zero)
  Start-Sleep -Milliseconds 110
  [W32O]::keybd_event([byte]$key, 0, 2, [IntPtr]::Zero)
  foreach ($m in ($mods | Sort-Object -Descending)) { [W32O]::keybd_event([byte]$m, 0, 2, [IntPtr]::Zero); Start-Sleep -Milliseconds 50 }
  Log "  sent chord '$chord'"
}
function ForceForeground([IntPtr]$h) {
  [void][W32O]::ShowWindow($h, 5)
  [void][W32O]::BringWindowToTop($h)
  [void][W32O]::SetForegroundWindow($h)
  Start-Sleep -Milliseconds 350
}
function AnswerDialogs([int]$procId, [string]$tag) {
  $n = 0
  foreach ($d in @(GetAppWindows $procId | Where-Object { $_.Vis -and $_.Cls -eq 'TMsgDialog' })) {
    $n++
    Log "DIALOG[$tag] $($d.Cls) '$($d.Txt)'"
    foreach ($k in @(GetChildren $d.H)) {
      if ($k.Txt.Length -gt 0) { Log "    child $($k.Cls) '$($k.Txt)' @ ($($k.L),$($k.T))" }
    }
    $tb = @(GetChildren $d.H | Where-Object { $_.Cls -eq 'TToolBar' })
    if ($tb.Count -gt 0) {
      $r = GetWinRect $tb[0].H
      ClickAt ($r.L + 18) ($r.T + 15)
      Log "    answered Yes via toolbar click"
    } else {
      [void][W32O]::PostMessageW($d.H, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)
      Log "    WM_CLOSE to dialog"
    }
    Start-Sleep -Milliseconds 900
  }
  $n
}

function GetPopups([int]$procId) {
  @(GetAppWindows $procId | Where-Object { $_.Vis -and $_.Cls -eq '#32768' })
}
function DumpMenu([int]$procId, [string]$tag) {
  # owner-drawn Delphi menus: GetMenuString returns nothing, but the Win32 menu
  # behind the popup still has an item count and per-item rects.
  # A hovered submenu is a SECOND #32768 window; the submenu is the rightmost one.
  $pops = GetPopups $procId
  if ($pops.Count -eq 0) { Log "  [$tag] no popup (#32768)"; return $null }
  $chosen = $pops | Sort-Object { (GetWinRect $_.H).L } -Descending | Select-Object -First 1
  Log "  [$tag] popups=$($pops.Count) chosen=$($chosen.H)"
  $hm = [W32O]::SendMessageW($chosen.H, 0x01E1, [IntPtr]::Zero, [IntPtr]::Zero)   # MN_GETHMENU
  if ($hm -eq [IntPtr]::Zero) { $hm = [W32O]::GetMenu($chosen.H) }
  $n = if ($hm -ne [IntPtr]::Zero) { [W32O]::GetMenuItemCount($hm) } else { -1 }
  Log "  [$tag] hmenu=$hm items=$n"
  $items = @()
  if ($n -gt 0) {
    for ($i = 0; $i -lt $n; $i++) {
      $r = New-Object W32O+RECT
      $ok = [W32O]::GetMenuItemRect($chosen.H, $hm, $i, [ref]$r)
      $items += [pscustomobject]@{ I = $i; L = $r.L; T = $r.T; R = $r.R; B = $r.B; Ok = $ok }
      Log ("    item[{0}] rect=({1},{2})-({3},{4}) ok={5}" -f $i, $r.L, $r.T, $r.R, $r.B, $ok)
    }
  }
  SaveScreen ($OutPrefix + '_menu_' + $tag + '.png')
  return ,$items
}
function GetVk([string]$c) {
  if ($c -match '^\d$') { return 0x30 + [int]$c }
  $map = @{ 't' = 0x54; 'y' = 0x59; 'e' = 0x45; 'n' = 0x4E; 'o' = 0x4F; 'k' = 0x4B;
            'back' = 0x08; 'esc' = 0x1B }
  if ($map.ContainsKey($c.ToLower())) { return $map[$c.ToLower()] }
  return 0
}
function TypeText([string]$s) {
  foreach ($ch in $s.ToCharArray()) {
    $vk = GetVk ([string]$ch)
    if ($vk -eq 0) { continue }
    [W32O]::keybd_event([byte]$vk, 0, 0, [IntPtr]::Zero)
    Start-Sleep -Milliseconds 60
    [W32O]::keybd_event([byte]$vk, 0, 2, [IntPtr]::Zero)
    Start-Sleep -Milliseconds 90
  }
  Log "  typed '$s'"
}

# ---------------------------------------------------------------- launch
$p = Start-Process -FilePath 'C:\supermemo\sm19.exe' -ArgumentList ('"' + $collectionFull + '"') -WorkingDirectory 'C:\supermemo' -PassThru
Log "pid=$($p.Id)  target=$collectionFull"

# 1) startup dialog ("This collection contains old statistics...") -> Yes
$dlgH = [IntPtr]::Zero
$seen = 0
for ($i = 0; $i -lt ($StartupSec * 2); $i++) {
  Start-Sleep -Milliseconds 500
  $p.Refresh()
  if ($p.HasExited) { throw "process exited early (code $($p.ExitCode))" }
  $wins = GetAppWindows $p.Id
  foreach ($a in @($wins | Where-Object { $_.Vis -and $_.Cls -eq 'TAboutBox' })) {
    [void][W32O]::PostMessageW($a.H, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)
  }
  $dlg = @($wins | Where-Object { $_.Vis -and $_.Cls -eq 'TMsgDialog' })
  if ($dlg.Count -gt 0) { $seen++; $dlgH = $dlg[0].H; if ($seen -ge 2) { break } } else { $seen = 0 }
}
if ($dlgH -ne [IntPtr]::Zero) {
  Log "startup dialog: $(GetWinText $dlgH)"
  ForceForeground $dlgH
  Start-Sleep -Milliseconds 400
  $tb = @(GetChildren $dlgH | Where-Object { $_.Cls -eq 'TToolBar' })
  if ($tb.Count -gt 0) {
    $tr = GetWinRect $tb[0].H
    ClickAt ($tr.L + 18) ($tr.T + 15)
    Log "  clicked Yes at $($tr.L + 18),$($tr.T + 15)"
  } else { Log '  no toolbar in startup dialog' }
} else { Log 'no startup dialog' }

# 2) wait for a real element window
$elH = [IntPtr]::Zero
$elTitle = ''
for ($i = 0; $i -lt ($StartupSec * 2); $i++) {
  Start-Sleep -Milliseconds 600
  $p.Refresh()
  if ($p.HasExited) { throw "process exited early (code $($p.ExitCode))" }
  [void](AnswerDialogs $p.Id 'startup')
  $wins = GetAppWindows $p.Id
  $el = @($wins | Where-Object { $_.Vis -and $_.Cls -eq 'TElWind' -and $_.Txt.Length -gt 0 })
  if ($el.Count -gt 0) { $elH = $el[0].H; $elTitle = $el[0].Txt; Log "element window title: $elTitle"; break }
}

# 3) prove the original opened OUR copy: it registers <parent>\<leaf>.Kno
$wantKno = Join-Path $parentDir ($leafName + '.Kno')
if ($elH -ne [IntPtr]::Zero) {
  if (-not (Test-Path -LiteralPath $wantKno)) {
    if (-not $p.HasExited) { $p.Kill() }
    throw "SAFETY: the original did NOT register our copy ($wantKno missing) - it opened something else. Killed."
  }
  Log "verified: original registered our copy via $wantKno"
} else {
  if (-not $p.HasExited) { $p.Kill() }
  throw 'SAFETY: element window never appeared; killed the process.'
}

# 4) actions
foreach ($act in ($Actions -split ';')) {
  $act = $act.Trim()
  if (-not $act) { continue }
  Log "ACTION $act"
  switch -Regex ($act) {
    '^shot$' {
      SaveScreen ($OutPrefix + '_screen.png')
      $ew = @(GetAppWindows $p.Id | Where-Object { $_.Cls -eq 'TElWind' })
      if ($ew.Count -gt 0) { SaveWin $ew[0].H ($OutPrefix + '_element.png') }
      break
    }
    '^contents$' {
      $ct = @(GetAppWindows $p.Id | Where-Object { $_.Cls -eq 'TContents' })
      if ($ct.Count -gt 0) {
        $h = $ct[0].H
        [void][W32O]::ShowWindow($h, 5)
        [void][W32O]::SetWindowPos($h, [IntPtr](-1), 40, 40, 780, 620, 0x0040)
        ForceForeground $h
        Start-Sleep -Milliseconds 1200
        Log "contents title: $(GetWinText $h)"
        foreach ($k in @(GetChildren $h)) { Log "  ctrl $($k.Cls) '$($k.Txt)' @ ($($k.L),$($k.T)) $($k.W)x$($k.Hh)" }
        SaveWin $h ($OutPrefix + '_contents.png')
      } else { Log '  no TContents window' }
      break
    }
    '^rawwins$' {
      foreach ($w in @(GetAppWindows $p.Id)) {
        Log ("  win vis={0} cls={1} '{2}'" -f $w.Vis, $w.Cls, $w.Txt)
        foreach ($k in @(GetChildren $w.H)) {
          if ($k.Cls -ne 'TToolBar' -or $k.W -gt 0) {
            Log ("     child {0} '{1}' @ ({2},{3}) {4}x{5}" -f $k.Cls, $k.Txt, $k.L, $k.T, $k.W, $k.Hh)
          }
        }
      }
      break
    }
    '^(params|priority)$' {
      $chord = if ($act -eq 'params') { 'ctrl+shift+p' } else { 'alt+p' }
      $ew = @(GetAppWindows $p.Id | Where-Object { $_.Cls -eq 'TElWind' })
      if ($ew.Count -eq 0) { Log '  no TElWind'; break }
      $ewH = $ew[0].H
      $r = GetWinRect $ewH
      ForceForeground $ewH
      ClickAt ($r.L + [int](($r.R - $r.L) / 2)) ($r.T + [int](($r.B - $r.T) * 0.62))
      Start-Sleep -Milliseconds 600
      SendChord $chord
      Start-Sleep -Milliseconds 1800
      [void](AnswerDialogs $p.Id $act)
      $dlgs = @(GetAppWindows $p.Id | Where-Object { $_.Vis -and ($_.Cls -match 'ElParam|PriorityDlg') })
      if ($dlgs.Count -eq 0) {
        Log "  dialog did NOT appear ($chord); windows now:"
        foreach ($w in @(GetAppWindows $p.Id)) { Log "    $($w.Cls) '$($w.Txt)'" }
      } else {
        foreach ($d in $dlgs) {
          Log "  dialog $($d.Cls) title='$($d.Txt)'"
          $kids = @(GetChildren $d.H)
          # only controls on the ACTIVE tab page carry live data; the other tab
          # pages keep their DFM design-time defaults (that is why the first dump
          # showed '100' / '01.01.2000' / '3.0')
          $pages = @($kids | Where-Object { $_.Cls -eq 'TTabSheet' })
          Log ('  tab pages: ' + (($pages | ForEach-Object { "$($_.Txt)@$($_.L),$($_.T) vis=$($_.Vis)" }) -join ' | '))
          foreach ($k in $kids) {
            Log ("    FIELD {0} '{1}' @ abs({2},{3}) {4}x{5} vis={6}" -f $k.Cls, $k.Txt,
                 $k.L, $k.T, $k.W, $k.Hh, $k.Vis)
          }
          SaveWin $d.H ($OutPrefix + '_' + $d.Cls + '.png')
          # the edit fields are filled in AFTER the form becomes visible; the first
          # enumeration still shows the DFM design-time defaults ('100' etc.), so
          # read again once the form has had time to populate
          Start-Sleep -Milliseconds 1500
          Log '  --- second pass (fields are populated late) ---'
          foreach ($k in @(GetChildren $d.H)) {
            if ($k.Cls -match '^T?Edit$|TComboBox|TMemo|TGroupButton|TRadioGroup') {
              Log ("    FIELD {0} '{1}' @ abs({2},{3}) {4}x{5} vis={6}" -f $k.Cls, $k.Txt,
                   $k.L, $k.T, $k.W, $k.Hh, $k.Vis)
            }
          }
          SaveWin $d.H ($OutPrefix + '_' + $d.Cls + '_2.png')
          # close with ESC = Cancel (writes nothing back); WM_CLOSE as fallback
          $closed = $false
          ForceForeground $d.H
          SendChord 'esc'
          Start-Sleep -Milliseconds 900
          if (-not (@(GetAppWindows $p.Id | Where-Object { $_.H -eq $d.H -and $_.Vis }).Count)) { $closed = $true }
          if (-not $closed) {
            [void][W32O]::PostMessageW($d.H, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)
            Start-Sleep -Milliseconds 900
            Log '    ESC did not close it -> WM_CLOSE'
          }
          Log ("    dialog closed=" + $closed)
        }
      }
      break
    }
    '^keys:(.+)$' {
      $chord = $Matches[1]
      $ew = @(GetAppWindows $p.Id | Where-Object { $_.Cls -eq 'TElWind' })
      if ($ew.Count -gt 0) {
        $r = GetWinRect $ew[0].H
        ForceForeground $ew[0].H
        ClickAt ($r.L + [int](($r.R - $r.L) / 2)) ($r.T + [int](($r.B - $r.T) * 0.62))
        Start-Sleep -Milliseconds 500
        SendChord $chord
        Start-Sleep -Milliseconds 1500
        [void](AnswerDialogs $p.Id 'keys')
        foreach ($w in @(GetAppWindows $p.Id)) { Log "    win $($w.Cls) '$($w.Txt)'" }
      }
      break
    }
    '^click:(-?\d+),(-?\d+)$' {
      $ew = @(GetAppWindows $p.Id | Where-Object { $_.Cls -eq 'TElWind' })
      if ($ew.Count -gt 0) {
        $r = GetWinRect $ew[0].H
        ForceForeground $ew[0].H
        ClickAt ($r.L + [int]$Matches[1]) ($r.T + [int]$Matches[2])
        Start-Sleep -Milliseconds 900
        [void](AnswerDialogs $p.Id 'click')
      }
      break
    }
    '^rclick:(-?\d+),(-?\d+)$' {
      $ew = @(GetAppWindows $p.Id | Where-Object { $_.Cls -eq 'TElWind' })
      if ($ew.Count -gt 0) {
        $r = GetWinRect $ew[0].H
        ForceForeground $ew[0].H
        ClickAt ($r.L + [int]$Matches[1]) ($r.T + [int]$Matches[2]) 'right'
        Start-Sleep -Milliseconds 900
      }
      break
    }
    '^learn(?::(\d+))?$' {
      # Ctrl+L = Learn (SMMain/TheMainMenu/MILearn/MILearnAll, ctrl+l).
      # In learning mode the element window title is the element being asked, so
      # the sequence of titles IS the learning-queue order.  Enter = grade Good.
      $n = if ($Matches[1]) { [int]$Matches[1] } else { 4 }
      $ew = @(GetAppWindows $p.Id | Where-Object { $_.Cls -eq 'TElWind' })
      if ($ew.Count -eq 0) { Log '  no TElWind'; break }
      $r = GetWinRect $ew[0].H
      ForceForeground $ew[0].H
      ClickAt ($r.L + [int](($r.R - $r.L) / 2)) ($r.T + [int](($r.B - $r.T) * 0.62))
      Start-Sleep -Milliseconds 700
      SendChord 'ctrl+l'
      Start-Sleep -Seconds 3
      [void](AnswerDialogs $p.Id 'learn-start')
      for ($i = 0; $i -lt $n; $i++) {
        $w = @(GetAppWindows $p.Id | Where-Object { $_.Cls -eq 'TElWind' })
        $t = if ($w.Count -gt 0) { GetWinText $w[0].H } else { '' }
        $sm = @(GetAppWindows $p.Id | Where-Object { $_.Cls -eq 'TSMMain' })
        $mt = if ($sm.Count -gt 0) { GetWinText $sm[0].H } else { '' }
        Log "  LEARN[$i] element title='$t'   main='$mt'"
        SaveScreen ($OutPrefix + '_learn' + $i + '.png')
        SendChord 'enter'
        Start-Sleep -Milliseconds 2200
        [void](AnswerDialogs $p.Id 'learn-next')
      }
      break
    }
    '^expand$' {
      # expand the Contents tree so element order is visible
      $ct = @(GetAppWindows $p.Id | Where-Object { $_.Cls -eq 'TContents' })
      if ($ct.Count -eq 0) { Log '  no TContents'; break }
      $h = $ct[0].H
      [void][W32O]::ShowWindow($h, 5)
      [void][W32O]::SetWindowPos($h, [IntPtr](-1), 40, 40, 900, 700, 0x0040)
      ForceForeground $h
      Start-Sleep -Milliseconds 1000
      $tree = @(GetChildren $h | Where-Object { $_.Cls -like '*Tree*' } | Select-Object -First 1)
      if ($tree.Count -eq 0) { Log '  no tree control'; break }
      # root expander is the little [+] at the left of the first row
      ClickAt ($tree[0].L + 22) ($tree[0].T + 12)
      Start-Sleep -Milliseconds 800
      # VK_MULTIPLY expands everything below the cursor in a VirtualStringTree
      [void][W32O]::PostMessageW($tree[0].H, 0x0100, [IntPtr]0x6A, [IntPtr]0x00370001)
      Start-Sleep -Milliseconds 600
      [void][W32O]::PostMessageW($tree[0].H, 0x0101, [IntPtr]0x6A, [IntPtr]0x00370001)
      Start-Sleep -Milliseconds 900
      Log "  contents title: $(GetWinText $h)"
      SaveWin $h ($OutPrefix + '_contents_expanded.png')
      break
    }
    '^add(?::(\d+))?$' {
      # SMMain/TheMainMenu/MIEdit/MIAddItem "Add a new item" = alt+a
      $n = if ($Matches[1]) { [int]$Matches[1] } else { 1 }
      for ($i = 0; $i -lt $n; $i++) {
        $ew = @(GetAppWindows $p.Id | Where-Object { $_.Cls -eq 'TElWind' })
        if ($ew.Count -eq 0) { Log '  no TElWind'; break }
        $r = GetWinRect $ew[0].H
        ForceForeground $ew[0].H
        ClickAt ($r.L + [int](($r.R - $r.L) / 2)) ($r.T + [int](($r.B - $r.T) * 0.62))
        Start-Sleep -Milliseconds 600
        SendChord 'alt+a'
        Start-Sleep -Milliseconds 2200
        [void](AnswerDialogs $p.Id 'add')
        $w = @(GetAppWindows $p.Id | Where-Object { $_.Cls -eq 'TElWind' })
        if ($w.Count -gt 0) { Log "  ADD[$i] new element title='$(GetWinText $w[0].H)'" }
        SaveScreen ($OutPrefix + '_add' + $i + '.png')
      }
      break
    }
    '^ctrclick:(-?\d+),(-?\d+)$' {
      # right click inside the Contents tree at window-relative coords, then
      # screenshot the popup menu (menus are owner-drawn, GetMenuString is empty)
      $ct = @(GetAppWindows $p.Id | Where-Object { $_.Cls -eq 'TContents' })
      if ($ct.Count -eq 0) { Log '  no TContents'; break }
      $h = $ct[0].H
      [void][W32O]::ShowWindow($h, 5)
      [void][W32O]::SetWindowPos($h, [IntPtr](-1), 40, 40, 900, 700, 0x0040)
      ForceForeground $h
      Start-Sleep -Milliseconds 800
      $r = GetWinRect $h
      ClickAt ($r.L + [int]$Matches[1]) ($r.T + [int]$Matches[2]) 'right'
      Start-Sleep -Milliseconds 900
      SaveScreen ($OutPrefix + '_ctxmenu.png')
      foreach ($w in @(GetAppWindows $p.Id)) { Log "    win $($w.Cls) '$($w.Txt)'" }
      break
    }
    '^ctx:(-?\d+),(-?\d+)$' {
      # right click inside the Contents tree, then dump the popup menu geometry
      $ct = @(GetAppWindows $p.Id | Where-Object { $_.Cls -eq 'TContents' })
      if ($ct.Count -eq 0) { Log '  no TContents'; break }
      $h = $ct[0].H
      [void][W32O]::ShowWindow($h, 5)
      [void][W32O]::SetWindowPos($h, [IntPtr](-1), 40, 40, 900, 700, 0x0040)
      ForceForeground $h
      Start-Sleep -Milliseconds 900
      $r = GetWinRect $h
      $script:menuItems = $null
      for ($try = 1; $try -le 3; $try++) {
        ForceForeground $h
        ClickAt ($r.L + [int]$Matches[1]) ($r.T + [int]$Matches[2]) 'right'
        Start-Sleep -Milliseconds 1200
        if (@(GetPopups $p.Id).Count -gt 0) { break }
        Log "  ctx retry $try (no popup yet)"
      }
      $script:menuItems = DumpMenu $p.Id 'ctx'
      break
    }
    '^menuhover:(\d+)$' {
      # hovering a parent item opens its submenu without closing the parent
      $i = [int]$Matches[1]
      if (-not $script:menuItems -or $i -ge $script:menuItems.Count) { Log "  no menu item $i"; break }
      $it = $script:menuItems[$i]
      $cx = [int](($it.L + $it.R) / 2); $cy = [int](($it.T + $it.B) / 2)
      [void][W32O]::SetCursorPos($cx, $cy)
      Start-Sleep -Milliseconds 1200
      Log "  hovered menu item[$i] at ($cx,$cy)"
      $script:menuItems = DumpMenu $p.Id 'sub'
      break
    }
    '^menuclick:(\d+)$' {
      $i = [int]$Matches[1]
      if (-not $script:menuItems -or $i -ge $script:menuItems.Count) { Log "  no menu item $i"; break }
      $it = $script:menuItems[$i]
      ClickAt ([int](($it.L + $it.R) / 2)) ([int](($it.T + $it.B) / 2))
      Start-Sleep -Milliseconds 1100
      Log "  clicked menu item[$i] at ($([int](($it.L + $it.R) / 2)),$([int](($it.T + $it.B) / 2)))"
      $script:menuItems = DumpMenu $p.Id 'sub'
      break
    }
    '^rawkeys:(.+)$' {
      # send a chord to whatever already has focus (e.g. the modal Input dialog)
      SendChord $Matches[1]
      Start-Sleep -Milliseconds 800
      break
    }
    '^type:(.+)$' {
      TypeText $Matches[1]
      Start-Sleep -Milliseconds 600
      break
    }
    '^esc$' {
      $fg = [W32O]::GetForegroundWindow()
      SendChord 'esc'
      Start-Sleep -Milliseconds 700
      break
    }
    '^wait:(\d+)$' {
      Start-Sleep -Seconds ([int]$Matches[1])
      break
    }
    default { Log "  unknown action '$act'" }
  }
}

Log 'windows at close time:'
foreach ($w in @(GetAppWindows $p.Id)) { Log "  win vis=$($w.Vis) cls=$($w.Cls) '$($w.Txt)'" }

# ---------------------------------------------------------------- clean close
Log 'requesting clean close (WM_CLOSE, no Kill)'
$main = @(GetAppWindows $p.Id | Where-Object { $_.Cls -eq 'TApplication' -or $_.Txt -like '*SuperMemo 19*' })
foreach ($m in $main) {
  [void][W32O]::PostMessageW($m.H, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)
  Log "  WM_CLOSE -> $($m.Cls) '$($m.Txt)'"
}
$exited = $false
for ($i = 0; $i -lt $CloseWaitSec; $i++) {
  Start-Sleep -Milliseconds 1000
  $p.Refresh()
  if ($p.HasExited) { $exited = $true; break }
  [void](AnswerDialogs $p.Id 'close')
}
if ($exited) {
  Log "clean exit, code=$($p.ExitCode)"
} else {
  $p.Refresh()
  if ($p.HasExited) {
    Log "clean exit, code=$($p.ExitCode)"
  } else {
    Log '!!! process did NOT exit cleanly after Ctrl-close; leaving it alive is NOT acceptable, killing'
    $p.Kill()
  }
}

# ---------------------------------------------------------------- safety proof
if ($sysFingerprint.Count -gt 0) {
  $changed = @()
  Get-ChildItem -LiteralPath $sysDir -File -Recurse -ErrorAction SilentlyContinue | ForEach-Object {
    $k = $_.FullName
    if ($sysFingerprint.ContainsKey($k)) {
      $old = $sysFingerprint[$k]
      if ($old.Len -ne $_.Length -or $old.MTime -ne $_.LastWriteTimeUtc) { $changed += "modified: $k" }
    } else { $changed += "new: $k" }
  }
  if ($changed.Count -gt 0) {
    Log '!!! SAFETY VIOLATION: pristine originals touched:'
    $changed | Select-Object -First 20 | ForEach-Object { Log "    $_" }
    throw "SAFETY: C:\supermemo\systems was modified during this run"
  } else { Log 'verified: C:\supermemo\systems untouched' }
}
Log 'done'
