param(
  [Parameter(Mandatory=$true)][string]$Collection,
  [Parameter(Mandatory=$true)][string]$OutPrefix,
  [int]$WaitMs = 2500
)
# 打开原版 SuperMemo 19 的一份副本，答掉启动的 Question 对话框，
# 把 Contents 树窗口抓下来，然后只关掉本脚本启动的那个进程。
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms

$cs = @'
using System;
using System.Text;
using System.Runtime.InteropServices;
public class W32T {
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
}
'@
Add-Type -TypeDefinition $cs

function GetWinText([IntPtr]$h) { $sb = New-Object System.Text.StringBuilder 512; [void][W32T]::GetWindowTextW($h,$sb,512); $sb.ToString() }
function GetWinClass([IntPtr]$h) { $sb = New-Object System.Text.StringBuilder 256; [void][W32T]::GetClassNameW($h,$sb,256); $sb.ToString() }
function GetWinRect([IntPtr]$h) { $r = New-Object W32T+RECT; [void][W32T]::GetWindowRect($h,[ref]$r); $r }
function GetAppWindows([int]$procId) {
  $script:found = New-Object System.Collections.ArrayList
  $target = [uint32]$procId
  $cb = [W32T+EnumProc]{ param($w,$l)
    $pp = 0; [void][W32T]::GetWindowThreadProcessId($w,[ref]$pp)
    if ($pp -eq $target) { [void]$script:found.Add([pscustomobject]@{ H=$w; Cls=(GetWinClass $w); Txt=(GetWinText $w); Vis=[W32T]::IsWindowVisible($w) }) }
    return $true }
  [void][W32T]::EnumWindows($cb,[IntPtr]::Zero)
  $script:found
}
function GetChildren([IntPtr]$h) {
  $script:kids = New-Object System.Collections.ArrayList
  $cb = [W32T+EnumProc]{ param($w,$l)
    [void]$script:kids.Add([pscustomobject]@{ H=$w; Cls=(GetWinClass $w); Txt=(GetWinText $w) }); return $true }
  [void][W32T]::EnumChildWindows($h,$cb,[IntPtr]::Zero)
  $script:kids
}
function ClickAt([int]$x,[int]$y) {
  [void][W32T]::SetCursorPos($x,$y); Start-Sleep -Milliseconds 200
  [void][W32T]::mouse_event(0x0002,0,0,0,[IntPtr]::Zero); Start-Sleep -Milliseconds 80
  [void][W32T]::mouse_event(0x0004,0,0,0,[IntPtr]::Zero)
}
function SaveWin([IntPtr]$h,[string]$out) {
  $r = GetWinRect $h
  $w = $r.R-$r.L; $hh = $r.B-$r.T
  if ($w -le 0 -or $hh -le 0) { "  empty rect"; return }
  [void][W32T]::SetForegroundWindow($h); Start-Sleep -Milliseconds 900
  $bmp = New-Object System.Drawing.Bitmap $w,$hh
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($r.L,$r.T,0,0,(New-Object System.Drawing.Size $w,$hh))
  $bmp.Save($out,[System.Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose(); $bmp.Dispose()
  "  saved=$out ${w}x${hh}"
}

$p = Start-Process -FilePath 'C:\supermemo\sm19.exe' -ArgumentList $Collection -WorkingDirectory 'C:\supermemo' -PassThru
"pid=$($p.Id)"

$dlgH = [IntPtr]::Zero
$seen = 0
for ($i=0; $i -lt 40; $i++) {
  Start-Sleep -Milliseconds 500
  $p.Refresh(); if ($p.HasExited) { "process exited early"; exit 1 }
  $wins = GetAppWindows $p.Id
  foreach ($a in @($wins | Where-Object { $_.Vis -and $_.Cls -eq 'TAboutBox' })) { [void][W32T]::ShowWindow($a.H,0) }
  $dlg = @($wins | Where-Object { $_.Vis -and $_.Cls -eq 'TMsgDialog' })
  if ($dlg.Count -gt 0) { $seen++; $dlgH = $dlg[0].H; if ($seen -ge 2) { break } } else { $seen = 0 }
}
if ($dlgH -ne [IntPtr]::Zero) {
  "dialog: $(GetWinText $dlgH)"
  [void][W32T]::SetForegroundWindow($dlgH); Start-Sleep -Milliseconds 500
  $tb = @(GetChildren $dlgH | Where-Object { $_.Cls -eq 'TToolBar' })
  if ($tb.Count -gt 0) { $tr = GetWinRect $tb[0].H; ClickAt ($tr.L+18) ($tr.T+15); "  clicked Yes" }
}
Start-Sleep -Milliseconds 1500

# 打开 Contents 树（工具栏最左的 Contents 按钮不一定开着，这里直接把它显示出来）
$ct = [IntPtr]::Zero
for ($i=0; $i -lt 20; $i++) {
  $wins = GetAppWindows $p.Id
  $c = @($wins | Where-Object { $_.Cls -eq 'TContents' })
  if ($c.Count -gt 0) { $ct = $c[0].H; break }
  Start-Sleep -Milliseconds 400
}
if ($ct -ne [IntPtr]::Zero) {
  [void][W32T]::ShowWindow($ct,5)
  [void][W32T]::SetWindowPos($ct,[IntPtr](-1),40,40,900,700,0x0040)
  Start-Sleep -Milliseconds 1200
  "contents title: $(GetWinText $ct)"
  SaveWin $ct ($OutPrefix + '_contents.png')
}

GetAppWindows $p.Id | Where-Object { $_.Vis } | ForEach-Object { "win cls=$($_.Cls) title=$($_.Txt)" }

Start-Sleep -Milliseconds 300
if (-not $p.HasExited) { $p.Kill() }
"closed pid=$($p.Id)"
