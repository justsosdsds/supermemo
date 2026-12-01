param(
  [Parameter(Mandatory=$true)][string]$Collection,
  [Parameter(Mandatory=$true)][string]$OutPrefix
)
# 打开副本，答掉 Question，然后把任何弹出来的 TMsgDialog 的内容（子窗口文本）打出来并截图；
# 最后展开 Contents 树并截图。
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms

$cs = @'
using System;
using System.Text;
using System.Runtime.InteropServices;
public class W32E {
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
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint flags, uint dx, uint dy, uint data, IntPtr extra);
  [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint msg, IntPtr wp, IntPtr lp);
}
'@
Add-Type -TypeDefinition $cs

function GetWinText([IntPtr]$h) { $sb = New-Object System.Text.StringBuilder 4096; [void][W32E]::GetWindowTextW($h,$sb,4096); $sb.ToString() }
function GetWinClass([IntPtr]$h) { $sb = New-Object System.Text.StringBuilder 256; [void][W32E]::GetClassNameW($h,$sb,256); $sb.ToString() }
function GetWinRect([IntPtr]$h) { $r = New-Object W32E+RECT; [void][W32E]::GetWindowRect($h,[ref]$r); $r }
function GetAppWindows([int]$procId) {
  $script:found = New-Object System.Collections.ArrayList
  $target = [uint32]$procId
  $cb = [W32E+EnumProc]{ param($w,$l)
    $pp = 0; [void][W32E]::GetWindowThreadProcessId($w,[ref]$pp)
    if ($pp -eq $target) { [void]$script:found.Add([pscustomobject]@{ H=$w; Cls=(GetWinClass $w); Txt=(GetWinText $w); Vis=[W32E]::IsWindowVisible($w) }) }
    return $true }
  [void][W32E]::EnumWindows($cb,[IntPtr]::Zero)
  $script:found
}
function GetChildren([IntPtr]$h) {
  $script:kids = New-Object System.Collections.ArrayList
  $cb = [W32E+EnumProc]{ param($w,$l)
    [void]$script:kids.Add([pscustomobject]@{ H=$w; Cls=(GetWinClass $w); Txt=(GetWinText $w) }); return $true }
  [void][W32E]::EnumChildWindows($h,$cb,[IntPtr]::Zero)
  $script:kids
}
function ClickAt([int]$x,[int]$y) {
  [void][W32E]::SetCursorPos($x,$y); Start-Sleep -Milliseconds 200
  [void][W32E]::mouse_event(0x0002,0,0,0,[IntPtr]::Zero); Start-Sleep -Milliseconds 80
  [void][W32E]::mouse_event(0x0004,0,0,0,[IntPtr]::Zero)
}
function SaveWin([IntPtr]$h,[string]$out) {
  $r = GetWinRect $h; $w = $r.R-$r.L; $hh = $r.B-$r.T
  if ($w -le 0 -or $hh -le 0) { return }
  [void][W32E]::SetForegroundWindow($h); Start-Sleep -Milliseconds 700
  $bmp = New-Object System.Drawing.Bitmap $w,$hh
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($r.L,$r.T,0,0,(New-Object System.Drawing.Size $w,$hh))
  $bmp.Save($out,[System.Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose(); $bmp.Dispose()
  "  saved=$out ${w}x${hh}"
}

$p = Start-Process -FilePath 'C:\supermemo\sm19.exe' -ArgumentList $Collection -WorkingDirectory 'C:\supermemo' -PassThru
"pid=$($p.Id)"

$seen = 0; $dlgH = [IntPtr]::Zero
for ($i=0; $i -lt 40; $i++) {
  Start-Sleep -Milliseconds 500
  $p.Refresh(); if ($p.HasExited) { "process exited early"; exit 1 }
  $wins = GetAppWindows $p.Id
  foreach ($a in @($wins | Where-Object { $_.Vis -and $_.Cls -eq 'TAboutBox' })) { [void][W32E]::ShowWindow($a.H,0) }
  $dlg = @($wins | Where-Object { $_.Vis -and $_.Cls -eq 'TMsgDialog' -and $_.Txt -eq 'Question' })
  if ($dlg.Count -gt 0) { $seen++; $dlgH = $dlg[0].H; if ($seen -ge 2) { break } } else { $seen = 0 }
}
if ($dlgH -ne [IntPtr]::Zero) {
  [void][W32E]::SetForegroundWindow($dlgH); Start-Sleep -Milliseconds 400
  $tb = @(GetChildren $dlgH | Where-Object { $_.Cls -eq 'TToolBar' })
  if ($tb.Count -gt 0) { $tr = GetWinRect $tb[0].H; ClickAt ($tr.L+18) ($tr.T+15); "answered Question: Yes" }
}
Start-Sleep -Milliseconds 2500

# 任何其它 TMsgDialog（Error / Warning）都把内容倒出来
$n = 0
foreach ($attempt in 1..4) {
  $wins = GetAppWindows $p.Id
  $err = @($wins | Where-Object { $_.Vis -and $_.Cls -eq 'TMsgDialog' -and $_.Txt -ne 'Question' })
  if ($err.Count -eq 0) { break }
  foreach ($d in $err) {
    $n++
    "DIALOG[$n] class=$($d.Cls) title=$($d.Txt)"
    foreach ($k in @(GetChildren $d.H)) {
      if ($k.Txt.Length -gt 0) { "   child cls=$($k.Cls) text=$($k.Txt)" }
    }
    SaveWin $d.H ($OutPrefix + "_dialog$n.png")
    $tb2 = @(GetChildren $d.H | Where-Object { $_.Cls -eq 'TToolBar' })
    if ($tb2.Count -gt 0) { $r2 = GetWinRect $tb2[0].H; ClickAt ($r2.L+18) ($r2.T+15); "   dismissed" }
    else { [void][W32E]::PostMessageW($d.H, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero); "   closed with WM_CLOSE" }
    Start-Sleep -Milliseconds 1200
  }
}
if ($n -eq 0) { "no Error/Warning dialog after load" }

# Contents 树：展开根节点
$ctH = [IntPtr]::Zero
$wins = GetAppWindows $p.Id
$c = @($wins | Where-Object { $_.Cls -eq 'TContents' })
if ($c.Count -gt 0) {
  $ctH = $c[0].H
  [void][W32E]::ShowWindow($ctH,5)
  [void][W32E]::SetWindowPos($ctH,[IntPtr](-1),40,40,900,700,0x0040)
  Start-Sleep -Milliseconds 1000
  $r = GetWinRect $ctH
  # 根节点左侧的 "+" 展开器
  ClickAt ($r.L+22) ($r.T+59)
  Start-Sleep -Milliseconds 900
  ClickAt ($r.L+22) ($r.T+59)
  Start-Sleep -Milliseconds 1200
  SaveWin $ctH ($OutPrefix + '_tree.png')
} else { "no TContents" }

Start-Sleep -Milliseconds 300
if (-not $p.HasExited) { $p.Kill() }
"closed pid=$($p.Id)"
