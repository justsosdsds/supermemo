param(
  [Parameter(Mandatory=$true)][string]$Collection,
  [int]$RowIndex = 2
)
# 用原版 SuperMemo 19 自己删一个子元素，然后正常关闭（让它落盘），
# 以便观察原版删除后各文件的形态（尤其 info\emptyslots.dat）。
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms

$cs = @'
using System;
using System.Text;
using System.Runtime.InteropServices;
public class W32D {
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

function GetWinText([IntPtr]$h) { $sb = New-Object System.Text.StringBuilder 4096; [void][W32D]::GetWindowTextW($h,$sb,4096); $sb.ToString() }
function GetWinClass([IntPtr]$h) { $sb = New-Object System.Text.StringBuilder 256; [void][W32D]::GetClassNameW($h,$sb,256); $sb.ToString() }
function GetWinRect([IntPtr]$h) { $r = New-Object W32D+RECT; [void][W32D]::GetWindowRect($h,[ref]$r); $r }
function GetAppWindows([int]$procId) {
  $script:found = New-Object System.Collections.ArrayList
  $target = [uint32]$procId
  $cb = [W32D+EnumProc]{ param($w,$l)
    $pp = 0; [void][W32D]::GetWindowThreadProcessId($w,[ref]$pp)
    if ($pp -eq $target) { [void]$script:found.Add([pscustomobject]@{ H=$w; Cls=(GetWinClass $w); Txt=(GetWinText $w); Vis=[W32D]::IsWindowVisible($w) }) }
    return $true }
  [void][W32D]::EnumWindows($cb,[IntPtr]::Zero)
  $script:found
}
function GetChildren([IntPtr]$h) {
  $script:kids = New-Object System.Collections.ArrayList
  $cb = [W32D+EnumProc]{ param($w,$l)
    $r = GetWinRect $w
    [void]$script:kids.Add([pscustomobject]@{ H=$w; Cls=(GetWinClass $w); Txt=(GetWinText $w); L=$r.L; T=$r.T; W=($r.R-$r.L); Hh=($r.B-$r.T) }); return $true }
  [void][W32D]::EnumChildWindows($h,$cb,[IntPtr]::Zero)
  $script:kids
}
function ClickAt([int]$x,[int]$y) {
  [void][W32D]::SetCursorPos($x,$y); Start-Sleep -Milliseconds 250
  [void][W32D]::mouse_event(0x0002,0,0,0,[IntPtr]::Zero); Start-Sleep -Milliseconds 100
  [void][W32D]::mouse_event(0x0004,0,0,0,[IntPtr]::Zero)
}
function DumpDialogs([int]$procId) {
  $n = 0
  foreach ($t in 1..4) {
    $wins = GetAppWindows $procId
    $err = @($wins | Where-Object { $_.Vis -and $_.Cls -eq 'TMsgDialog' })
    if ($err.Count -eq 0) { break }
    foreach ($d in $err) {
      $n++
      "DIALOG[$n] title=$($d.Txt)"
      foreach ($k in @(GetChildren $d.H)) { if ($k.Txt.Length -gt 0) { "   child cls=$($k.Cls) text=$($k.Txt)" } }
      $tb = @(GetChildren $d.H | Where-Object { $_.Cls -eq 'TToolBar' })
      if ($tb.Count -gt 0) { $r = GetWinRect $tb[0].H; ClickAt ($r.L+18) ($r.T+15); "   answered Yes" }
      else { [void][W32D]::PostMessageW($d.H, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero); "   WM_CLOSE" }
      Start-Sleep -Milliseconds 1200
    }
  }
  $n
}

$p = Start-Process -FilePath 'C:\supermemo\sm19.exe' -ArgumentList $Collection -WorkingDirectory 'C:\supermemo' -PassThru
"pid=$($p.Id)"
$seen = 0; $dlgH = [IntPtr]::Zero
for ($i=0; $i -lt 40; $i++) {
  Start-Sleep -Milliseconds 500
  $p.Refresh(); if ($p.HasExited) { "exited early"; exit 1 }
  $wins = GetAppWindows $p.Id
  foreach ($a in @($wins | Where-Object { $_.Vis -and $_.Cls -eq 'TAboutBox' })) { [void][W32D]::ShowWindow($a.H,0) }
  $dlg = @($wins | Where-Object { $_.Vis -and $_.Cls -eq 'TMsgDialog' -and $_.Txt -eq 'Question' })
  if ($dlg.Count -gt 0) { $seen++; $dlgH = $dlg[0].H; if ($seen -ge 2) { break } } else { $seen = 0 }
}
if ($dlgH -ne [IntPtr]::Zero) {
  [void][W32D]::SetForegroundWindow($dlgH); Start-Sleep -Milliseconds 400
  $tb = @(GetChildren $dlgH | Where-Object { $_.Cls -eq 'TToolBar' })
  if ($tb.Count -gt 0) { $r = GetWinRect $tb[0].H; ClickAt ($r.L+18) ($r.T+15); "answered Question: Yes" }
}
Start-Sleep -Milliseconds 2000

$ct = @(GetAppWindows $p.Id | Where-Object { $_.Cls -eq 'TContents' })
if ($ct.Count -eq 0) { "no TContents"; $p.Kill(); exit 1 }
$ctH = $ct[0].H
[void][W32D]::ShowWindow($ctH,5)
[void][W32D]::SetWindowPos($ctH,[IntPtr](-1),40,40,900,700,0x0040)
[void][W32D]::SetForegroundWindow($ctH)
Start-Sleep -Milliseconds 1200

$kids = @(GetChildren $ctH)
$tree = @($kids | Where-Object { $_.Cls -like '*Tree*' })[0]
$th = $tree.H
ClickAt ($tree.L + 40) ($tree.T + 12)
Start-Sleep -Milliseconds 400
[void][W32D]::PostMessageW($th, 0x0100, [IntPtr]0x6A, [IntPtr]0x00370001)
Start-Sleep -Milliseconds 900
"tree expanded; clicking row $RowIndex (a child)"
# 行高约 34 px，第一行是根
ClickAt ($tree.L + 140) ($tree.T + 12 + 34 * $RowIndex)
Start-Sleep -Milliseconds 800

# 底部工具栏的 Delete 按钮（相对 TContents 客户区约 x=400,y=715 - 窗口顶 40,40 -> 绝对位置算一下）
$r = GetWinRect $ctH
ClickAt ($r.L + 400) ($r.T + 675)
Start-Sleep -Milliseconds 1500
"-- dialogs after Delete --"
$dn = DumpDialogs $p.Id
"dialogs: $dn"
Start-Sleep -Milliseconds 800

# 正常关闭：发 WM_CLOSE 给主窗口，等它自己落盘退出
"-- closing --"
$wins = GetAppWindows $p.Id
$main = @($wins | Where-Object { $_.Cls -eq 'TApplication' -or $_.Txt -like '*SuperMemo 19*' })
foreach ($m in $main) { [void][W32D]::PostMessageW($m.H, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero); "WM_CLOSE -> $($m.Cls) '$($m.Txt)'" }
for ($i=0; $i -lt 30; $i++) { Start-Sleep -Milliseconds 700; $p.Refresh(); if ($p.HasExited) { break } }
if (-not $p.HasExited) { "still running -> dumping dialogs"; [void](DumpDialogs $p.Id); Start-Sleep -Milliseconds 1500; $p.Refresh() }
if (-not $p.HasExited) { "force kill"; $p.Kill() } else { "exited on its own, code=$($p.ExitCode)" }
