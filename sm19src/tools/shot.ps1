param(
  [Parameter(Mandatory=$true)][string]$ExeArgs,
  [Parameter(Mandatory=$true)][string]$Out,
  [int]$WaitMs = 2500,
  [string]$TitleMatch = 'Element Window'
)

Add-Type -AssemblyName System.Drawing
Add-Type @"
using System;
using System.Text;
using System.Runtime.InteropServices;
public class W32 {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L,T,R,B; }
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr p, EnumProc cb, IntPtr l);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
}
"@

function Get-Text($h) {
  $sb = New-Object System.Text.StringBuilder 512
  [void][W32]::GetWindowTextW($h, $sb, 512)
  return $sb.ToString()
}
function Get-Cls($h) {
  $sb = New-Object System.Text.StringBuilder 256
  [void][W32]::GetClassNameW($h, $sb, 256)
  return $sb.ToString()
}

$exe = Join-Path (Split-Path $PSScriptRoot -Parent) 'sm19.exe'
$work = Split-Path $exe -Parent
$p = Start-Process -FilePath $exe -ArgumentList $ExeArgs -WorkingDirectory $work -PassThru
"pid=$($p.Id)"

$h = [IntPtr]::Zero
$cap = ''
for ($i = 0; $i -lt 60; $i++) {
  Start-Sleep -Milliseconds 200
  $p.Refresh()
  if ($p.HasExited) { "process exited early"; break }
  $script:hit = [IntPtr]::Zero
  $script:hitcap = ''
  $target = [uint32]$p.Id
  $cb = [W32+EnumProc]{
    param($w, $l)
    $pp = 0
    [void][W32]::GetWindowThreadProcessId($w, [ref]$pp)
    if ($pp -eq $target -and [W32]::IsWindowVisible($w)) {
      $t = Get-Text $w
      if ((Get-Cls $w) -eq 'Window' -and $t.StartsWith($TitleMatch)) {
        $script:hit = $w
        $script:hitcap = $t
        return $false
      }
    }
    return $true
  }
  [void][W32]::EnumWindows($cb, [IntPtr]::Zero)
  if ($script:hit -ne [IntPtr]::Zero) { $h = $script:hit; $cap = $script:hitcap; break }
}
if ($h -eq [IntPtr]::Zero) { "no window found"; if (-not $p.HasExited) { $p.Kill() }; exit 1 }
"title=$cap"

[void][W32]::ShowWindow($h, 5)
[void][W32]::SetWindowPos($h, [IntPtr](-1), 40, 20, 0, 0, 0x0001 -bor 0x0040)
[void][W32]::SetForegroundWindow($h)
Start-Sleep -Milliseconds $WaitMs

$r = New-Object W32+RECT
[void][W32]::GetWindowRect($h, [ref]$r)
$bw = $r.R - $r.L
$bh = $r.B - $r.T
"rect=$($r.L),$($r.T) ${bw}x${bh}"

$bmp = New-Object System.Drawing.Bitmap $bw, $bh
$g = [System.Drawing.Graphics]::FromImage($bmp)
$hdc = $g.GetHdc()
$ok = [W32]::PrintWindow($h, $hdc, 2)
$g.ReleaseHdc($hdc)
if (-not $ok) {
  "PrintWindow failed, falling back to screen copy"
  $g.CopyFromScreen($r.L, $r.T, 0, 0, (New-Object System.Drawing.Size $bw, $bh))
}
$bmp.Save($Out, [System.Drawing.Imaging.ImageFormat]::Png)
$g.Dispose(); $bmp.Dispose()
"saved=$Out"

Start-Sleep -Milliseconds 200
if (-not $p.HasExited) { $p.CloseMainWindow() | Out-Null; Start-Sleep -Milliseconds 600 }
if (-not $p.HasExited) { $p.Kill() }
"closed pid=$($p.Id)"
