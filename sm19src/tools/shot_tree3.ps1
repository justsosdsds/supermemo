param(
  [Parameter(Mandatory=$true)][string]$Collection,
  [Parameter(Mandatory=$true)][string]$OutPrefix
)
# 打开副本 -> 答 Question -> 找 TContents -> 列出子窗口 -> 给树控件发 VK_MULTIPLY('*' 全展开)
# -> 截图。
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms

$cs = @'
using System;
using System.Text;
using System.Runtime.InteropServices;
public class W32X {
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
  [DllImport("user32.dll")] public static extern IntPtr SendMessageW(IntPtr h, uint msg, IntPtr wp, IntPtr lp);
}
'@
Add-Type -TypeDefinition $cs

function GetWinText([IntPtr]$h) { $sb = New-Object System.Text.StringBuilder 4096; [void][W32X]::GetWindowTextW($h,$sb,4096); $sb.ToString() }
function GetWinClass([IntPtr]$h) { $sb = New-Object System.Text.StringBuilder 256; [void][W32X]::GetClassNameW($h,$sb,256); $sb.ToString() }
function GetWinRect([IntPtr]$h) { $r = New-Object W32X+RECT; [void][W32X]::GetWindowRect($h,[ref]$r); $r }
function GetAppWindows([int]$procId) {
  $script:found = New-Object System.Collections.ArrayList
  $target = [uint32]$procId
  $cb = [W32X+EnumProc]{ param($w,$l)
    $pp = 0; [void][W32X]::GetWindowThreadProcessId($w,[ref]$pp)
    if ($pp -eq $target) { [void]$script:found.Add([pscustomobject]@{ H=$w; Cls=(GetWinClass $w); Txt=(GetWinText $w); Vis=[W32X]::IsWindowVisible($w) }) }
    return $true }
  [void][W32X]::EnumWindows($cb,[IntPtr]::Zero)
  $script:found
}
function GetChildren([IntPtr]$h) {
  $script:kids = New-Object System.Collections.ArrayList
  $cb = [W32X+EnumProc]{ param($w,$l)
    $r = GetWinRect $w
    [void]$script:kids.Add([pscustomobject]@{ H=$w; Cls=(GetWinClass $w); Txt=(GetWinText $w); L=$r.L; T=$r.T; W=($r.R-$r.L); Hh=($r.B-$r.T) }); return $true }
  [void][W32X]::EnumChildWindows($h,$cb,[IntPtr]::Zero)
  $script:kids
}
function ClickAt([int]$x,[int]$y) {
  [void][W32X]::SetCursorPos($x,$y); Start-Sleep -Milliseconds 200
  [void][W32X]::mouse_event(0x0002,0,0,0,[IntPtr]::Zero); Start-Sleep -Milliseconds 80
  [void][W32X]::mouse_event(0x0004,0,0,0,[IntPtr]::Zero)
}
function SaveWin([IntPtr]$h,[string]$out) {
  $r = GetWinRect $h; $w = $r.R-$r.L; $hh = $r.B-$r.T
  if ($w -le 0 -or $hh -le 0) { return }
  [void][W32X]::SetForegroundWindow($h); Start-Sleep -Milliseconds 700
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
  foreach ($a in @($wins | Where-Object { $_.Vis -and $_.Cls -eq 'TAboutBox' })) { [void][W32X]::ShowWindow($a.H,0) }
  $dlg = @($wins | Where-Object { $_.Vis -and $_.Cls -eq 'TMsgDialog' -and $_.Txt -eq 'Question' })
  if ($dlg.Count -gt 0) { $seen++; $dlgH = $dlg[0].H; if ($seen -ge 2) { break } } else { $seen = 0 }
}
if ($dlgH -ne [IntPtr]::Zero) {
  [void][W32X]::SetForegroundWindow($dlgH); Start-Sleep -Milliseconds 400
  $tb = @(GetChildren $dlgH | Where-Object { $_.Cls -eq 'TToolBar' })
  if ($tb.Count -gt 0) { $rr = GetWinRect $tb[0].H; ClickAt ($rr.L+18) ($rr.T+15); "answered Question: Yes" }
}
Start-Sleep -Milliseconds 2000

$ctH = [IntPtr]::Zero
$c = @(GetAppWindows $p.Id | Where-Object { $_.Cls -eq 'TContents' })
if ($c.Count -gt 0) { $ctH = $c[0].H }
if ($ctH -eq [IntPtr]::Zero) { "no TContents"; $p.Kill(); exit 1 }

[void][W32X]::ShowWindow($ctH,5)
[void][W32X]::SetWindowPos($ctH,[IntPtr](-1),40,40,900,700,0x0040)
[void][W32X]::SetForegroundWindow($ctH)
Start-Sleep -Milliseconds 1200

"children of TContents:"
$kids = @(GetChildren $ctH)
foreach ($k in $kids) { "  cls=$($k.Cls) rect=$($k.L),$($k.T) ${($k.W)}x$($k.Hh) text='$($k.Txt)'" }

$tree = @($kids | Where-Object { $_.Cls -like '*Tree*' -or $_.Cls -like '*reeView*' })
if ($tree.Count -eq 0) {
  # 退而求其次：给最大的那个子窗口发
  $tree = @($kids | Sort-Object { $_.W * $_.Hh } -Descending | Select-Object -First 1)
}
"using tree handle cls=$($tree[0].Cls)"
$th = $tree[0].H
[void][W32X]::SetForegroundWindow($ctH)
ClickAt ($tree[0].L + 40) ($tree[0].T + 12)      # 先点一下根节点，给树焦点
Start-Sleep -Milliseconds 500
[void][W32X]::PostMessageW($th, 0x0100, [IntPtr]0x6A, [IntPtr]0x00370001)   # VK_MULTIPLY
Start-Sleep -Milliseconds 800
[void][W32X]::PostMessageW($th, 0x0101, [IntPtr]0x6A, [IntPtr]0x00370001)   # WM_KEYUP
Start-Sleep -Milliseconds 1200
SaveWin $ctH ($OutPrefix + '_tree.png')

Start-Sleep -Milliseconds 300
if (-not $p.HasExited) { $p.Kill() }
"closed pid=$($p.Id)"
