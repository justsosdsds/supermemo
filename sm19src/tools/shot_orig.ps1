param(
  [Parameter(Mandatory=$true)][string]$Collection,
  [Parameter(Mandatory=$true)][string]$OutPrefix,
  [int]$WaitMs = 3000
)
# Open a collection copy with the ORIGINAL SuperMemo 19 (C:\supermemo\sm19.exe).
# The startup "Question" dialog ("This collection contains old statistics...")
# is a Delphi TToolBar with drawn toolbuttons, so it is answered with a real
# mouse click on the "Yes" toolbutton. Then the screen is captured.
# Only the process started here is closed.
#
# ============================================================================
# SAFETY GUARDS  (added after an incident where the original SuperMemo opened
# the DEFAULT collection instead of the requested copy and rewrote its
# collection.ini / history.sub / Outstanding.sub / stats/*)
#
#   1. $Collection must be an existing directory.
#   2. It must NOT resolve under C:\supermemo\systems  (the pristine originals).
#   3. The argument is quoted, so paths with spaces still reach the right file.
#
# If the original still opens something else, it will be visible in the
# "element window title" line and the script aborts without touching originals.
# ============================================================================

$ErrorActionPreference = 'Stop'

$collectionFull = [System.IO.Path]::GetFullPath($Collection).TrimEnd('\')
if (-not (Test-Path -LiteralPath $collectionFull -PathType Container)) {
  throw "SAFETY: collection folder does not exist: $collectionFull"
}

# ---------------------------------------------------------------------------
# GUARD 3 (2026-12-01, second incident): NAME COLLISION
#
# SuperMemo resolves a collection by its NAME through its own registry
# (the <name>.Kno file next to the folder), NOT by the path we pass on the
# command line.  If our copy's basename matches a registered collection, the
# original silently opens the REGISTERED one.
#
# The previous guard compared the element-window title against the folder
# name.  That is wrong: the title is the collection's INTERNAL name from
# collection.ini / the .Kno, so it never matches the folder and the guard
# either false-positives or misses the real swap.
#
# Correct checks:
#   a) refuse if the basename collides with any registered collection
#   b) after launch, prove the original opened OUR copy by requiring
#      <parent>\<basename>.Kno to appear next to it
# ---------------------------------------------------------------------------
$parentDir = Split-Path $collectionFull -Parent
$leafName  = Split-Path $collectionFull -Leaf

$registeredNames = @()
$sysDir = 'C:\supermemo\systems'
if (Test-Path -LiteralPath $sysDir) {
  $registeredNames = @(Get-ChildItem -LiteralPath $sysDir -Filter '*.Kno' -File -ErrorAction SilentlyContinue |
                       ForEach-Object { $_.BaseName })
}
# also honour collections named in the global ini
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
         "SuperMemo would open the registered one. Use a unique name, e.g. '${leafName}_run42'.")
}

# the skeleton of a collection must be there, otherwise the original shows a
# "no such collection" path we do not want to automate
if (-not (Test-Path -LiteralPath (Join-Path $collectionFull 'info\ElementInfo.dat'))) {
  throw "SAFETY: '$collectionFull' does not look like a collection (info\ElementInfo.dat missing)"
}

# fingerprint the pristine originals so we can prove afterwards that nothing
# under C:\supermemo\systems changed
$sysFingerprint = @{}
if (Test-Path -LiteralPath $sysDir) {
  Get-ChildItem -LiteralPath $sysDir -File -Recurse -ErrorAction SilentlyContinue | ForEach-Object {
    $sysFingerprint[$_.FullName] = @{ Len = $_.Length; MTime = $_.LastWriteTimeUtc }
  }
}

$forbidden = [System.IO.Path]::GetFullPath('C:\supermemo\systems').TrimEnd('\')
if ($collectionFull.StartsWith($forbidden, [System.StringComparison]::OrdinalIgnoreCase)) {
  throw "SAFETY: refusing to open an ORIGINAL collection ($collectionFull). Copy it somewhere else first."
}

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms

$cs = @'
using System;
using System.Text;
using System.Runtime.InteropServices;
public class W32P {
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
}
'@
Add-Type -TypeDefinition $cs

function GetWinText([IntPtr]$h) {
  $sb = New-Object System.Text.StringBuilder 512
  [void][W32P]::GetWindowTextW($h, $sb, 512)
  $sb.ToString()
}
function GetWinClass([IntPtr]$h) {
  $sb = New-Object System.Text.StringBuilder 256
  [void][W32P]::GetClassNameW($h, $sb, 256)
  $sb.ToString()
}
function GetWinRect([IntPtr]$h) {
  $r = New-Object W32P+RECT
  [void][W32P]::GetWindowRect($h, [ref]$r)
  $r
}
function GetAppWindows([int]$procId) {
  $script:found = New-Object System.Collections.ArrayList
  $target = [uint32]$procId
  $cb = [W32P+EnumProc]{
    param($w, $l)
    $pp = 0
    [void][W32P]::GetWindowThreadProcessId($w, [ref]$pp)
    if ($pp -eq $target) {
      [void]$script:found.Add([pscustomobject]@{
        H = $w; Cls = (GetWinClass $w); Txt = (GetWinText $w); Vis = [W32P]::IsWindowVisible($w)
      })
    }
    return $true
  }
  [void][W32P]::EnumWindows($cb, [IntPtr]::Zero)
  $script:found
}
function GetChildren([IntPtr]$h) {
  $script:kids = New-Object System.Collections.ArrayList
  $cb = [W32P+EnumProc]{
    param($w, $l)
    [void]$script:kids.Add([pscustomobject]@{ H = $w; Cls = (GetWinClass $w); Txt = (GetWinText $w) })
    return $true
  }
  [void][W32P]::EnumChildWindows($h, $cb, [IntPtr]::Zero)
  $script:kids
}
function ClickAt([int]$x, [int]$y) {
  [void][W32P]::SetCursorPos($x, $y)
  Start-Sleep -Milliseconds 200
  [void][W32P]::mouse_event(0x0002, 0, 0, 0, [IntPtr]::Zero)   # LEFTDOWN
  Start-Sleep -Milliseconds 80
  [void][W32P]::mouse_event(0x0004, 0, 0, 0, [IntPtr]::Zero)   # LEFTUP
}
function SaveRect([int]$x, [int]$y, [int]$w, [int]$h, [string]$out) {
  if ($w -le 0 -or $h -le 0) { "  empty rect for $out"; return }
  $bmp = New-Object System.Drawing.Bitmap $w, $h
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($x, $y, 0, 0, (New-Object System.Drawing.Size $w, $h))
  $bmp.Save($out, [System.Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose(); $bmp.Dispose()
  "  saved=$out ${w}x${h}"
}
function SaveWin([IntPtr]$h, [string]$out) {
  $r = GetWinRect $h
  [void][W32P]::SetForegroundWindow($h)
  Start-Sleep -Milliseconds 900
  SaveRect $r.L $r.T ($r.R - $r.L) ($r.B - $r.T) $out
}
function SaveScreen([string]$out) {
  $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
  SaveRect $b.X $b.Y $b.Width $b.Height $out
}

$p = Start-Process -FilePath 'C:\supermemo\sm19.exe' -ArgumentList ('"' + $collectionFull + '"') -WorkingDirectory 'C:\supermemo' -PassThru
"pid=$($p.Id)  target=$collectionFull"

# 1) 等 Question 对话框稳定出现，然后点它的 "Yes" 工具按钮
$seen = 0
$dlgH = [IntPtr]::Zero
for ($i = 0; $i -lt 40; $i++) {
  Start-Sleep -Milliseconds 500
  $p.Refresh()
  if ($p.HasExited) { "process exited early"; exit 1 }
  $wins = GetAppWindows $p.Id
  foreach ($a in @($wins | Where-Object { $_.Vis -and $_.Cls -eq 'TAboutBox' })) {
    [void][W32P]::PostMessageW($a.H, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)
  }
  $dlg = @($wins | Where-Object { $_.Vis -and $_.Cls -eq 'TMsgDialog' })
  if ($dlg.Count -gt 0) { $seen++; $dlgH = $dlg[0].H; if ($seen -ge 2) { break } } else { $seen = 0 }
}
if ($dlgH -ne [IntPtr]::Zero) {
  "dialog: $(GetWinText $dlgH)"
  [void][W32P]::SetForegroundWindow($dlgH)
  Start-Sleep -Milliseconds 500
  $tb = @(GetChildren $dlgH | Where-Object { $_.Cls -eq 'TToolBar' })
  if ($tb.Count -gt 0) {
    $tr = GetWinRect $tb[0].H
    # "Yes" 是工具栏第一个按钮，约在左起第 18 px、上下居中处
    ClickAt ($tr.L + 18) ($tr.T + 15)
    "  clicked Yes at $($tr.L + 18),$($tr.T + 15)"
  } else {
    "  no toolbar in dialog"
  }
} else {
  "no startup dialog"
}

# 2) 等元素窗口真的装进一个元素（标题比 'Element Window' 长）
$elH = [IntPtr]::Zero
for ($i = 0; $i -lt 40; $i++) {
  Start-Sleep -Milliseconds 600
  $p.Refresh()
  if ($p.HasExited) { "process exited early"; exit 1 }
  $wins = GetAppWindows $p.Id
  foreach ($d in @($wins | Where-Object { $_.Vis -and $_.Cls -eq 'TMsgDialog' })) {
    "dialog again: $(GetWinText $d.H)"
    $tb2 = @(GetChildren $d.H | Where-Object { $_.Cls -eq 'TToolBar' })
    if ($tb2.Count -gt 0) { $tr2 = GetWinRect $tb2[0].H; ClickAt ($tr2.L + 18) ($tr2.T + 15) }
  }
  $el = @($wins | Where-Object { $_.Vis -and $_.Cls -eq 'TElWind' -and $_.Txt.Length -gt 0 })
  if ($el.Count -gt 0) { $elH = $el[0].H; "element window title: $($el[0].Txt)"; break }
}

# --- SAFETY: prove the original opened OUR copy.
# The element-window title is the collection's INTERNAL name, not the folder
# name, so it cannot be used here. Instead require the registry marker
# <parent>\<leaf>.Kno to exist next to our copy: the original creates it when
# (and only when) it registers this very collection.
$wantKno = Join-Path $parentDir ($leafName + '.Kno')
if ($elH -ne [IntPtr]::Zero) {
  if (-not (Test-Path -LiteralPath $wantKno)) {
    if (-not $p.HasExited) { $p.Kill() }
    throw ("SAFETY: the original did NOT register our copy " +
           "($wantKno is missing), so it opened something else. " +
           "Process killed. Element-window title was: '$($elTitle)'.")
  }
  "verified: original registered our copy via $wantKno"
} elseif (-not $p.HasExited) {
  $p.Kill()
  throw "SAFETY: element window never appeared; killed the process."
}

GetAppWindows $p.Id | ForEach-Object { "win vis=$($_.Vis) cls=$($_.Cls) title=$($_.Txt)" }

if ($elH -ne [IntPtr]::Zero) {
  [void][W32P]::ShowWindow($elH, 5)
  [void][W32P]::SetForegroundWindow($elH)
  Start-Sleep -Milliseconds $WaitMs
  SaveScreen ($OutPrefix + '_screen.png')
  SaveWin $elH ($OutPrefix + '_element.png')
}

# 3) Contents 树
$ct = @(GetAppWindows $p.Id | Where-Object { $_.Cls -eq 'TContents' })
if ($ct.Count -gt 0) {
  $h = $ct[0].H
  [void][W32P]::ShowWindow($h, 5)
  [void][W32P]::SetWindowPos($h, [IntPtr](-1), 60, 40, 760, 560, 0x0040)
  [void][W32P]::SetForegroundWindow($h)
  Start-Sleep -Milliseconds 2500
  "contents title: $(GetWinText $h)"
  SaveWin $h ($OutPrefix + '_contents.png')
} else { "  no TContents window" }

# Graceful close: ElementInfo.dat is only written back on a CLEAN exit.
# A plain Kill() leaves only the appended RepetitionHistory.dat behind
# (found the hard way by agent-27: the original never persisted its changes).
Start-Sleep -Milliseconds 300
if (-not $p.HasExited) {
  $main = @(GetAppWindows $p.Id | Where-Object { $_.Vis -and $_.Txt.Length -gt 0 } | Select-Object -First 1)
  if ($main.Count -gt 0) {
    [void][W32P]::PostMessageW($main[0].H, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)   # WM_CLOSE
    "sent WM_CLOSE to '$($main[0].Txt)'"
    for ($w = 0; $w -lt 20; $w++) {
      Start-Sleep -Milliseconds 250
      $p.Refresh()
      if ($p.HasExited) { break }
    }
  }
}
if (-not $p.HasExited) {
  "graceful close timed out; killing pid=$($p.Id)"
  $p.Kill()
} else {
  "closed pid=$($p.Id) (clean)"
}

# --- SAFETY: prove nothing under C:\supermemo\systems changed.
if ($sysFingerprint.Count -gt 0) {
  $changed = @()
  Get-ChildItem -LiteralPath $sysDir -File -Recurse -ErrorAction SilentlyContinue | ForEach-Object {
    $k = $_.FullName
    if ($sysFingerprint.ContainsKey($k)) {
      $old = $sysFingerprint[$k]
      if ($old.Len -ne $_.Length -or $old.MTime -ne $_.LastWriteTimeUtc) { $changed += "modified: $k" }
    } else {
      $changed += "new: $k"
    }
  }
  if ($changed.Count -gt 0) {
    "!!! SAFETY VIOLATION: the pristine originals were touched:"
    $changed | Select-Object -First 20 | ForEach-Object { "    $_" }
    throw "SAFETY: C:\supermemo\systems was modified during this run ($($changed.Count) files). Investigate before continuing."
  } else {
    "verified: C:\supermemo\systems untouched"
  }
}
