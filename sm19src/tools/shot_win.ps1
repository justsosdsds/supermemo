param(
  [Parameter(Mandatory=$true)][int]$TargetPid,
  [Parameter(Mandatory=$true)][string]$Out,
  [string]$TitleMatch = 'Learn - '
)

# Saves a PNG of one window of one process, using PrintWindow (PW_RENDERFULLCONTENT)
# so a window of another process drawn on top cannot pollute the shot.
# Used by tools/learn_shots.py, which drives the Learn form's buttons.

Add-Type -AssemblyName System.Drawing
Add-Type @"
using System;
using System.Text;
using System.Runtime.InteropServices;
public class W32S {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L,T,R,B; }
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr l);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
}
"@

function Get-Text($h) {
  $sb = New-Object System.Text.StringBuilder 512
  [void][W32S]::GetWindowTextW($h, $sb, 512)
  return $sb.ToString()
}

$script:hit = [IntPtr]::Zero
$target = [uint32]$TargetPid
$cb = [W32S+EnumProc]{
  param($w, $l)
  $pp = 0
  [void][W32S]::GetWindowThreadProcessId($w, [ref]$pp)
  if ($pp -eq $target -and [W32S]::IsWindowVisible($w)) {
    $t = Get-Text $w
    if ($t.StartsWith($TitleMatch)) {
      $script:hit = $w
      return $false
    }
  }
  return $true
}
[void][W32S]::EnumWindows($cb, [IntPtr]::Zero)

if ($script:hit -eq [IntPtr]::Zero) {
  "no window for pid=$TargetPid title~'$TitleMatch'"
  exit 1
}

$h = $script:hit
$r = New-Object W32S+RECT
[void][W32S]::GetWindowRect($h, [ref]$r)
$bw = $r.R - $r.L
$bh = $r.B - $r.T
if ($bw -le 0 -or $bh -le 0) { "bad rect ${bw}x${bh}"; exit 2 }

$bmp = New-Object System.Drawing.Bitmap $bw, $bh
$g = [System.Drawing.Graphics]::FromImage($bmp)
$hdc = $g.GetHdc()
$ok = [W32S]::PrintWindow($h, $hdc, 2)
$g.ReleaseHdc($hdc)
$g.Dispose()
$bmp.Save($Out, [System.Drawing.Imaging.ImageFormat]::Png)
$bmp.Dispose()
"title=[$(Get-Text $h)] rect=${bw}x${bh} printwindow=$ok saved=$Out"
exit 0
