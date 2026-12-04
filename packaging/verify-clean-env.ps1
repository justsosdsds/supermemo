<#
.SYNOPSIS
  干净环境验证：在「PATH 里没有 java / 没有 CEF / 没有 Gradle，且用户 profile 全新」的
  环境块下启动便携版，测量冷/温启动，截图确认渲染，并检查进程生命周期。

.DESCRIPTION
  做到什么程度（别把它当「真·干净机器」）：
    ✔ 真正干净的是**进程环境块**：PATH 只留 Windows\System32 等四个目录，删掉
      JAVA_HOME / JDK_HOME / GRADLE_HOME / CLASSPATH / _JAVA_OPTIONS / JAVA_TOOL_OPTIONS；
      LOCALAPPDATA / APPDATA / USERPROFILE / TEMP 全部指向刚建的空目录
      （模拟「新用户 profile、没跑过本程序」）。
    ✔ 真正检查的是产物自带的 runtime\bin\server\jvm.dll（jpackage 镜像里**没有**
      bin\java.exe，JVM 由 SuperMemoKotlin.exe 内嵌加载）与 cef\libcef.dll 能否用起来。
    ✔ CEF 的归属用**进程可执行文件路径**判定（ExecutablePath 必须在便携目录内），
      避免把别的实例的 jcef_helper 算进来。
    ✘ 不是干净机器：本机仍装着 JDK/Zulu、VC++ 运行时、注册表里有历史项，也没换机器。
      所以「没装 Java 的机器一定能跑」是**推断**，依据是自带 runtime image +
      干净环境里 `where java` 找不到。

.PARAMETER PortableDir
  便携版根目录（含 SuperMemoKotlin.exe 与 SuperMemoKotlin-portable.cmd），
  也可以直接给解压出来的 zip 目录。

.PARAMETER Collection
  启动时用 --open= 打开的集合目录（含 collection.ini）。

.PARAMETER Slot
  启动后选中第 N 个槽位（默认 0 = 不指定）。

.PARAMETER ReaderMode
  chromium（JFrame + JCEF 宿主，真正压 CEF）| compose（默认宿主）| auto（不传该参数）

.PARAMETER Runs
  重复启动次数（第一次是冷启动，后面是温启动）。默认 3。

.PARAMETER Skip
  Lifecycle | Repeat | ForceKill | All
#>
[CmdletBinding()]
param(
    [string]$PortableDir = 'C:\sm19pkg\stage\SuperMemoKotlin-1.0.0-portable',
    [string]$Collection = '',
    [int]$Slot = 0,
    [ValidateSet('auto', 'chromium', 'compose')][string]$ReaderMode = 'chromium',
    [string]$OutDir,
    [int]$TimeoutSec = 180,
    [int]$SettleAfterRenderMs = 2500,
    [int]$Runs = 3,
    [string[]]$Skip = @()
)

$ErrorActionPreference = 'Continue'
$script:RepoRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
if (-not $OutDir) { $OutDir = Join-Path $script:RepoRoot 'dist\clean-env' }
$pkgExe = 'SuperMemoKotlin.exe'
$launcher = Join-Path $PortableDir 'SuperMemoKotlin-portable.cmd'
$imageExe = Join-Path $PortableDir $pkgExe
$cefDirCands = @((Join-Path $PortableDir 'localappdata\SuperMemoKotlin\cef'), (Join-Path $PortableDir 'cef'))
$realCef = Join-Path $env:LOCALAPPDATA 'SuperMemoKotlin\cef'
$WM_CLOSE = 0x0010

$evidence = [ordered]@{
    startedAt = (Get-Date).ToString('o')
    machine = [ordered]@{
        os = (Get-CimInstance Win32_OperatingSystem).Caption
        build = [System.Environment]::OSVersion.Version.ToString()
        psver = $PSVersionTable.PSVersion.ToString()
        user = $env:USERNAME; computer = $env:COMPUTERNAME
        cpuLoadHint = 'timings 在共享机器上采集，后台可能有 gradle 构建，见 timingsNote'
    }
    inputs = [ordered]@{ portableDir = $PortableDir; collection = $Collection; slot = $Slot; readerMode = $ReaderMode; runs = $Runs }
    envPreflight = [ordered]@{}
    bundleAudit = [ordered]@{}
    coldStart = [ordered]@{}
    runs = @()
    lifecycle = [ordered]@{}
    repeatLaunch = [ordered]@{}
    forceKill = [ordered]@{}
    screenshots = @()
    verdict = [ordered]@{}
}

# ═════════════════════════════════════════════════════════════════════════════
# 0. 基础设施
# ═════════════════════════════════════════════════════════════════════════════
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
if (-not ('SmPkgW32' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public class SmPkgW32 {
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
}
'@
}

function New-CleanProfile {
    param([string]$Root)
    if (Test-Path -LiteralPath $Root) { Remove-Item -LiteralPath $Root -Recurse -Force -ErrorAction SilentlyContinue }
    foreach ($d in @('', 'LocalAppData', 'AppData\Roaming', 'AppData\Local', 'Temp', 'User')) {
        New-Item -ItemType Directory -Path (Join-Path $Root $d) -Force | Out-Null
    }
}

function New-CleanEnv {
    param([string]$ProfileRoot)
    $sysroot = $env:SystemRoot
    [ordered]@{
        SystemRoot              = $sysroot
        windir                  = $sysroot
        SystemDrive             = $env:SystemDrive
        ComSpec                 = "$sysroot\System32\cmd.exe"
        PATH                    = "$sysroot\System32;$sysroot;$sysroot\System32\Wbem;$sysroot\System32\WindowsPowerShell\v1.0"
        PATHEXT                 = '.COM;.EXE;.BAT;.CMD'
        TEMP                    = (Join-Path $ProfileRoot 'Temp')
        TMP                     = (Join-Path $ProfileRoot 'Temp')
        LOCALAPPDATA            = (Join-Path $ProfileRoot 'AppData\Local')
        APPDATA                 = (Join-Path $ProfileRoot 'AppData\Roaming')
        USERPROFILE             = (Join-Path $ProfileRoot 'User')
        USERNAME                = $env:USERNAME
        USERDOMAIN              = $env:USERDOMAIN
        COMPUTERNAME            = $env:COMPUTERNAME
        NUMBER_OF_PROCESSORS    = '8'
        PROCESSOR_ARCHITECTURE  = 'AMD64'
        OS                      = 'Windows_NT'
        ProgramData             = $env:ProgramData
        ProgramFiles            = $env:ProgramFiles
        'ProgramFiles(x86)'     = ${env:ProgramFiles(x86)}
        ProgramW6432            = $env:ProgramW6432
        CommonProgramFiles      = $env:CommonProgramFiles
        PUBLIC                  = $env:PUBLIC
    }
}

function New-ProbePsInfo {
    param([System.Collections.Specialized.OrderedDictionary]$EnvBlock, [string]$File, [string]$Arguments)
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $File
    $psi.Arguments = $Arguments
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.EnvironmentVariables.Clear()
    foreach ($k in $EnvBlock.Keys) { $psi.EnvironmentVariables[$k] = [string]$EnvBlock[$k] }
    return $psi
}

function Invoke-InCleanEnv {
    param([System.Collections.Specialized.OrderedDictionary]$EnvBlock, [string]$Exe, [string]$Arguments, [int]$WaitMs = 20000)
    $psi = New-ProbePsInfo -EnvBlock $EnvBlock -File $Exe -Arguments $Arguments
    try {
        $p = [System.Diagnostics.Process]::Start($psi)
        $out = $p.StandardOutput.ReadToEnd()
        $err = $p.StandardError.ReadToEnd()
        if (-not $p.WaitForExit($WaitMs)) { try { $p.Kill() } catch { } ; return [pscustomobject]@{ code = -999; out = $out; err = $err } }
        return [pscustomobject]@{ code = $p.ExitCode; out = $out; err = $err }
    } catch {
        return [pscustomobject]@{ code = -1; out = ''; err = $_.Exception.Message }
    }
}

# ── 只认「属于本便携目录」的进程，避免把别的实例算进来 ────────────────────────
function Test-OwnPath { param($Path) $Path -and ($Path -like "$PortableDir*") }
function Get-AppProcesses {
    @(Get-Process -Name 'SuperMemoKotlin' -ErrorAction SilentlyContinue |
        Where-Object { Test-OwnPath $_.Path })
}
function Get-AppWindows {
    @(Get-AppProcesses | Where-Object { $_.MainWindowHandle -ne 0 })
}
function Get-BundledCefHelpers {
    @(Get-CimInstance Win32_Process -Filter "Name='jcef_helper.exe'" -ErrorAction SilentlyContinue |
        Where-Object { Test-OwnPath $_.ExecutablePath })
}
function Get-ForeignCefHelpers {
    @(Get-CimInstance Win32_Process -Filter "Name='jcef_helper.exe'" -ErrorAction SilentlyContinue |
        Where-Object { -not (Test-OwnPath $_.ExecutablePath) })
}

function Save-WindowShot {
    param([IntPtr]$Hwnd, [string]$Path)
    $r = New-Object SmPkgW32+RECT
    if (-not [SmPkgW32]::GetWindowRect($Hwnd, [ref]$r)) { return $false }
    $w = $r.R - $r.L; $h = $r.B - $r.T
    if ($w -le 0 -or $h -le 0) { return $false }
    try {
        $bmp = New-Object System.Drawing.Bitmap $w, $h
        $g = [System.Drawing.Graphics]::FromImage($bmp)
        $g.CopyFromScreen($r.L, $r.T, 0, 0, (New-Object System.Drawing.Size $w, $h))
        $g.Dispose()
        $bmp.Save($Path, [System.Drawing.Imaging.ImageFormat]::Png)
        $bmp.Dispose()
        return $true
    } catch { return $false }
}

function Start-Portable {
    param([System.Collections.Specialized.OrderedDictionary]$EnvBlock, [string]$ExtraArgs)
    $appArgs = $ExtraArgs
    if ($Collection) { $appArgs = ("--open=$Collection " + $appArgs).Trim() }
    if ($Slot -gt 0) { $appArgs = ($appArgs + " --slot=$Slot").Trim() }
    if ($ReaderMode -ne 'auto') { $appArgs = ($appArgs + " --reader=$ReaderMode").Trim() }
    $cmdLine = '/c ""' + $launcher + '" ' + $appArgs + '"'
    $psi = New-ProbePsInfo -EnvBlock $EnvBlock -File $EnvBlock['ComSpec'] -Arguments $cmdLine
    $psi.RedirectStandardOutput = $false
    $psi.RedirectStandardError = $false
    [void][System.Diagnostics.Process]::Start($psi)
    return $appArgs
}

function Stop-OwnApp {
    $procs = Get-AppProcesses
    foreach ($p in $procs) {
        $old = $ErrorActionPreference
        $ErrorActionPreference = 'SilentlyContinue'
        & taskkill.exe /F /T /PID $p.Id *> $null
        $ErrorActionPreference = $old
    }
    $dl = (Get-Date).AddSeconds(15)
    while ((Get-Date) -lt $dl -and (Get-AppProcesses).Count -gt 0) { Start-Sleep -Milliseconds 150 }
    Start-Sleep -Milliseconds 1200
    # 只清理**自己的**孤儿 helper
    foreach ($h in (Get-BundledCefHelpers)) {
        $old = $ErrorActionPreference; $ErrorActionPreference = 'SilentlyContinue'
        Stop-Process -Id $h.ProcessId -Force -ErrorAction SilentlyContinue
        $ErrorActionPreference = $old
    }
}

function Close-OwnApp {
    param([int]$WaitMs = 25000)
    $wins = Get-AppWindows
    if ($wins.Count -eq 0) { return [pscustomobject]@{ sent = $false; exited = ((Get-AppProcesses).Count -eq 0); ms = 0; reason = 'no window' } }
    [void][SmPkgW32]::PostMessage($wins[0].MainWindowHandle, $WM_CLOSE, [IntPtr]::Zero, [IntPtr]::Zero)
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while ($sw.ElapsedMilliseconds -lt $WaitMs) {
        Start-Sleep -Milliseconds 100
        if ((Get-AppProcesses).Count -eq 0) { break }
    }
    $sw.Stop()
    $gone = ((Get-AppProcesses).Count -eq 0)
    [pscustomobject]@{ sent = $true; exited = $gone; ms = [int]$sw.ElapsedMilliseconds; reason = $(if ($gone) { 'WM_CLOSE' } else { 'still alive' }) }
}

function Get-JarDiagClasses {
    param([string]$JarPath)
    $res = @()
    if (-not (Test-Path -LiteralPath $JarPath)) { return $res }
    Add-Type -AssemblyName System.IO.Compression -ErrorAction SilentlyContinue
    Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
    $z = [System.IO.Compression.ZipFile]::OpenRead($JarPath)
    try {
        $res = @($z.Entries | Where-Object {
                $_.FullName -match 'com/supermemo/(tools|audit)/' -and -not $_.FullName.EndsWith('/')
            } | ForEach-Object { $_.FullName })
    } finally { $z.Dispose() }
    return $res
}

Write-Host "== verify-clean-env ==" -ForegroundColor Cyan
Write-Host "  portable : $PortableDir"
Write-Host "  reader   : $ReaderMode    collection: '$Collection'   slot=$Slot   runs=$Runs"
Write-Host "  out      : $OutDir"
New-Item -ItemType Directory -Path $OutDir -Force | Out-Null

# ═════════════════════════════════════════════════════════════════════════════
# 1. 环境体检
# ═════════════════════════════════════════════════════════════════════════════
Write-Host "`n[1/7] 环境体检（证明本机有 java，但给应用的干净环境里没有）" -ForegroundColor Cyan
$profileRoot = Join-Path $OutDir 'cleanprofile'
New-CleanProfile -Root $profileRoot
$cleanEnv = New-CleanEnv -ProfileRoot $profileRoot

$hostJava = @(Get-Command java -All -ErrorAction SilentlyContinue | ForEach-Object { $_.Source })
$ev = $evidence.envPreflight
$ev['hostJavaOnPath'] = $hostJava
$ev['hostJavaHome'] = $env:JAVA_HOME
$ev['cleanPath'] = $cleanEnv['PATH']
$ev['cleanLocalAppData'] = $cleanEnv['LOCALAPPDATA']
$wj = Invoke-InCleanEnv -EnvBlock $cleanEnv -Exe "$env:SystemRoot\System32\where.exe" -Arguments 'java'
$wg = Invoke-InCleanEnv -EnvBlock $cleanEnv -Exe "$env:SystemRoot\System32\where.exe" -Arguments 'gradle'
$jh = Invoke-InCleanEnv -EnvBlock $cleanEnv -Exe "$env:SystemRoot\System32\cmd.exe" -Arguments '/c set JAVA_HOME'
$ev['whereJava_rc'] = $wj.code
$ev['whereJava_out'] = ($wj.out + $wj.err).Trim()
$ev['whereGradle_rc'] = $wg.code
$ev['setJAVA_HOME_out'] = ($jh.out + $jh.err).Trim()
$ev['javaExeInCleanPath'] = [bool]($wj.code -eq 0 -and $wj.out.Trim())
$ev['javaHomeInCleanEnv'] = [bool]($jh.out -match 'JAVA_HOME=')
$ev['cleanProfileHadCef'] = Test-Path -LiteralPath (Join-Path $cleanEnv['LOCALAPPDATA'] 'SuperMemoKotlin\cef')
# 真实用户 profile 的 CEF 缓存「指纹」：跑完如果没变化，就证明没有下载/重装
$ev['realProfileCefPath'] = $realCef
if (Test-Path -LiteralPath $realCef) {
    $lock = Get-Item -LiteralPath (Join-Path $realCef 'install.lock') -ErrorAction SilentlyContinue
    $ev['realProfileCefFiles'] = @(Get-ChildItem -LiteralPath $realCef -Recurse -File).Count
    $ev['realProfileCefLockMtime'] = if ($lock) { $lock.LastWriteTime.ToString('o') } else { '' }
}
Write-Host ("  宿主机 PATH 上的 java: {0} 个" -f $hostJava.Count)
Write-Host ("  干净环境 where java : rc={0} out='{1}'" -f $wj.code, $ev['whereJava_out'])
Write-Host ("  干净环境 JAVA_HOME  : '{0}'" -f $ev['setJAVA_HOME_out'])
Write-Host ("  干净 profile 里有 CEF: {0}" -f $ev['cleanProfileHadCef'])

# ═════════════════════════════════════════════════════════════════════════════
# 2. 产物自审
# ═════════════════════════════════════════════════════════════════════════════
Write-Host "`n[2/7] 产物自审" -ForegroundColor Cyan
$audit = $evidence.bundleAudit
$audit['exeExists'] = Test-Path -LiteralPath $imageExe
$audit['launcherExists'] = Test-Path -LiteralPath $launcher
$runtimeJvm = Join-Path $PortableDir 'runtime\bin\server\jvm.dll'
$runtimeJavaDll = Join-Path $PortableDir 'runtime\bin\java.dll'
$runtimeJavaExe = Join-Path $PortableDir 'runtime\bin\java.exe'
$audit['bundledJavaExe'] = Test-Path -LiteralPath $runtimeJavaExe
$audit['bundledJvmDll'] = Test-Path -LiteralPath $runtimeJvm
$audit['bundledJavaDll'] = Test-Path -LiteralPath $runtimeJavaDll
if ($audit['bundledJvmDll']) { $audit['bundledJvmBytes'] = (Get-Item -LiteralPath $runtimeJvm).Length }
$release = Join-Path $PortableDir 'runtime\release'
if (Test-Path -LiteralPath $release) {
    $txt = Get-Content -LiteralPath $release -Raw
    $audit['runtimeJavaVersion'] = ([regex]::Match($txt, 'JAVA_VERSION="([^"]+)"')).Groups[1].Value
    $audit['runtimeModules'] = ([regex]::Match($txt, 'MODULES="([^"]+)"')).Groups[1].Value
}
$cefDir = $cefDirCands | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
$audit['cefDir'] = $cefDir
if ($cefDir) {
    $cf = @(Get-ChildItem -LiteralPath $cefDir -Recurse -File)
    $audit['cefFiles'] = $cf.Count
    $audit['cefMB'] = [math]::Round((($cf | Measure-Object -Property Length -Sum).Sum) / 1MB, 1)
    $audit['cefHasInstallLock'] = Test-Path -LiteralPath (Join-Path $cefDir 'install.lock')
    $audit['cefHasBuildMeta'] = Test-Path -LiteralPath (Join-Path $cefDir 'build_meta.json')
    $audit['cefHasLibcef'] = Test-Path -LiteralPath (Join-Path $cefDir 'libcef.dll')
    if ($audit['cefHasBuildMeta']) {
        $audit['cefReleaseTag'] = (Get-Content -LiteralPath (Join-Path $cefDir 'build_meta.json') -Raw | ConvertFrom-Json).release_tag
    }
}
$appDir = Join-Path $PortableDir 'app'
$appJar = Get-ChildItem -LiteralPath $appDir -Filter 'supermemo-replica-*.jar' -File -ErrorAction SilentlyContinue | Select-Object -First 1
if ($appJar) {
    $audit['appJar'] = $appJar.Name
    $audit['appJarMB'] = [math]::Round($appJar.Length / 1MB, 2)
    $audit['hasJcefmavenJar'] = [bool](Get-ChildItem -LiteralPath $appDir -Filter 'jcefmaven*.jar' -File -ErrorAction SilentlyContinue)
    $audit['hasJcefApiJar'] = [bool](Get-ChildItem -LiteralPath $appDir -Filter 'jcef-api*.jar' -File -ErrorAction SilentlyContinue)
    $diag = Get-JarDiagClasses -JarPath $appJar.FullName
    $audit['diagCliInJar'] = $diag
    $audit['diagCliCount'] = $diag.Count
}
$appMB = 0; $rtMB = 0
foreach ($pair in @(@('app', $appDir), @('runtime', (Join-Path $PortableDir 'runtime')))) {
    $f = @(Get-ChildItem -LiteralPath $pair[1] -Recurse -File -ErrorAction SilentlyContinue)
    $mb = [math]::Round((($f | Measure-Object -Property Length -Sum).Sum) / 1MB, 1)
    if ($pair[0] -eq 'app') { $appMB = $mb } else { $rtMB = $mb }
}
$audit['appMB'] = $appMB
$audit['runtimeMB'] = $rtMB

Write-Host ("  exe/launcher : {0} / {1}" -f $audit['exeExists'], $audit['launcherExists'])
Write-Host ("  自带 runtime : jvm.dll={0} java.dll={1} java.exe={2} ver={3}" -f `
    $audit['bundledJvmDll'], $audit['bundledJavaDll'], $audit['bundledJavaExe'], $audit['runtimeJavaVersion'])
Write-Host ("  自带 CEF     : {0} 文件 / {1} MB  tag={2}" -f $audit['cefFiles'], $audit['cefMB'], $audit['cefReleaseTag'])
Write-Host ("  jcefmaven/jcef-api jar: {0} / {1}" -f $audit['hasJcefmavenJar'], $audit['hasJcefApiJar'])
Write-Host ("  诊断 CLI 混入: {0} 个 class" -f $audit['diagCliCount'])
$diag | ForEach-Object { Write-Host ("     - " + $_) -ForegroundColor Yellow }

# ═════════════════════════════════════════════════════════════════════════════
# 3. 启动计时（Run 1 = 冷启动，后续 = 温启动）
# ═════════════════════════════════════════════════════════════════════════════
Write-Host "`n[3/7] 启动计时 + 截图" -ForegroundColor Cyan
$foreign = @(Get-ForeignCefHelpers)
Write-Host ("  启动前：本目录 app 进程 {0} 个；本目录 CEF helper {1} 个；**别的实例**的 CEF helper {2} 个（不参与统计）" -f `
    (Get-AppProcesses).Count, (Get-BundledCefHelpers).Count, $foreign.Count)
$evidence.coldStart['foreignHelpersBefore'] = $foreign.Count

$allRuns = @()
for ($i = 1; $i -le $Runs; $i++) {
    if ($i -eq 1) { New-CleanProfile -Root $profileRoot; $cleanEnv = New-CleanEnv -ProfileRoot $profileRoot }
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $usedArgs = Start-Portable -EnvBlock $cleanEnv -ExtraArgs ''
    $tWin = $null; $tHelper = $null; $tRender = $null
    $deadline = (Get-Date).AddSeconds($TimeoutSec)
    while ((Get-Date) -lt $deadline) {
        Start-Sleep -Milliseconds 50
        $ms = [int]$sw.ElapsedMilliseconds
        if ($null -eq $tWin -and (Get-AppWindows).Count -gt 0) {
            $tWin = $ms
            $w = (Get-AppWindows)[0]
            [void][SmPkgW32]::ShowWindow($w.MainWindowHandle, 9)
            [void][SmPkgW32]::SetForegroundWindow($w.MainWindowHandle)
        }
        if ($null -eq $tHelper -and (Get-BundledCefHelpers).Count -gt 0) { $tHelper = $ms }
        if ($null -eq $tRender -and (Get-BundledCefHelpers | Where-Object { $_.CommandLine -match '--type=renderer' })) { $tRender = $ms }
        if ($null -ne $tRender -and ($ms - $tRender) -gt $SettleAfterRenderMs) { break }
        if ($null -ne $tWin -and $null -eq $tHelper -and ($ms - $tWin) -gt 25000 -and $ReaderMode -eq 'compose') { break }
        if ($null -ne $tWin -and ($ms - $tWin) -gt 30000 -and $ReaderMode -eq 'chromium') { break }
    }
    $sw.Stop()
    Start-Sleep -Milliseconds 600
    $shots = @()
    $wins = Get-AppWindows
    if ($wins.Count -gt 0) {
        [void][SmPkgW32]::SetForegroundWindow($wins[0].MainWindowHandle)
        Start-Sleep -Milliseconds 400
        $p1 = Join-Path $OutDir ("run{0}-final.png" -f $i)
        if (Save-WindowShot -Hwnd $wins[0].MainWindowHandle -Path $p1) { $shots += $p1 }
    }
    $helpers = Get-BundledCefHelpers
    $run = [ordered]@{
        index = $i
        coldOrWarm = $(if ($i -eq 1) { 'cold(fresh profile)' } else { 'warm' })
        args = $usedArgs
        tWindowMs = $tWin
        tCefHelperMs = $tHelper
        tCefRendererMs = $tRender
        observeMs = [int]$sw.ElapsedMilliseconds
        windows = (Get-AppWindows).Count
        appProcs = (Get-AppProcesses).Count
        bundledHelpers = $helpers.Count
        helperTypes = @($helpers | ForEach-Object { [regex]::Match($_.CommandLine, '--type=([\w-]+)').Groups[1].Value } | Select-Object -Unique)
        helperExePath = $(if ($helpers.Count -gt 0) { $helpers[0].ExecutablePath } else { '' })
        cleanProfileHasCef = Test-Path -LiteralPath (Join-Path $cleanEnv['LOCALAPPDATA'] 'SuperMemoKotlin\cef')
        bundledTempHasCefProfile = Test-Path -LiteralPath (Join-Path $PortableDir 'localappdata\Temp\Default')
        screenshots = $shots
    }
    $allRuns += $run
    $evidence.screenshots += @($shots)
    Write-Host ("  run#{0} {1,-22} 窗口 {2} ms / CEF {3} ms / renderer {4} ms  截图 {5} 张" -f `
        $i, $run.coldOrWarm, $tWin, $tHelper, $tRender, $shots.Count)
    # 关掉，准备下一轮
    $c = Close-OwnApp
    Start-Sleep -Milliseconds 2500
    $run['closeMs'] = $c.ms
    $run['closeReason'] = $c.reason
    $run['bundledHelpersAfterClose'] = (Get-BundledCefHelpers).Count
    if ($run['bundledHelpersAfterClose'] -gt 0) { Stop-OwnApp; Start-Sleep -Milliseconds 1500 }
}
$evidence.runs = $allRuns
$first = $allRuns[0]
$evidence.coldStart['argsUsed'] = $first.args
$evidence.coldStart['tWindowMs'] = $first.tWindowMs
$evidence.coldStart['tCefHelperMs'] = $first.tCefHelperMs
$evidence.coldStart['tCefRendererMs'] = $first.tCefRendererMs
$evidence.coldStart['cleanProfileHasCefAfter'] = $first.cleanProfileHasCef
$evidence.coldStart['bundledTempCefProfile'] = $first.bundledTempHasCefProfile
$evidence.coldStart['helperExePath'] = $first.helperExePath
$evidence.coldStart['timingsNote'] = '共享机器：采集时后台可能有 gradle 构建，绝对值偏大；跨 run 的相对关系更可信'
$winTimes = @($allRuns | Where-Object { $_.tWindowMs } | ForEach-Object { $_.tWindowMs })
if ($winTimes.Count -gt 0) {
    $evidence.coldStart['tWindowStats'] = [ordered]@{
        runs = $winTimes -join ','; min = ($winTimes | Measure-Object -Minimum).Minimum
        max = ($winTimes | Measure-Object -Maximum).Maximum
        median = ($winTimes | Sort-Object)[[int][math]::Floor($winTimes.Count / 2)]
    }
}
# 真实 profile 的 CEF 有没有被动过
if ($ev.Contains('realProfileCefLockMtime')) {
    $lockNow = Get-Item -LiteralPath (Join-Path $realCef 'install.lock') -ErrorAction SilentlyContinue
    $ev['realProfileCefLockMtimeAfter'] = if ($lockNow) { $lockNow.LastWriteTime.ToString('o') } else { 'gone' }
    $ev['realProfileCefUntouched'] = ($ev['realProfileCefLockMtimeAfter'] -eq $ev['realProfileCefLockMtime'])
    $ev['realProfileCefFilesAfter'] = @(Get-ChildItem -LiteralPath $realCef -Recurse -File).Count
}

# ═════════════════════════════════════════════════════════════════════════════
# 4. 正常退出：jcef_helper 必须为 0（已在每个 run 后记录）
# ═════════════════════════════════════════════════════════════════════════════
Write-Host "`n[4/7] 正常退出（WM_CLOSE）" -ForegroundColor Cyan
$closeStats = @($allRuns | ForEach-Object { $_.closeMs })
$evidence.lifecycle['closeMsPerRun'] = $closeStats
$evidence.lifecycle['helpersAfterClosePerRun'] = @($allRuns | ForEach-Object { $_.bundledHelpersAfterClose })
$evidence.lifecycle['allClean'] = [bool](($evidence.lifecycle['helpersAfterClosePerRun'] | Measure-Object -Maximum).Maximum -eq 0)
Write-Host ("  退出耗时: {0} ms" -f ($closeStats -join ', '))
Write-Host ("  退出后残留 jcef_helper: {0}" -f ($evidence.lifecycle['helpersAfterClosePerRun'] -join ', '))

# ═════════════════════════════════════════════════════════════════════════════
# 5. 重复启动
# ═════════════════════════════════════════════════════════════════════════════
if (-not ($Skip -contains 'Repeat' -or $Skip -contains 'All')) {
    Write-Host "`n[5/7] 重复启动（同一目录连开两次）" -ForegroundColor Cyan
    Stop-OwnApp; Start-Sleep -Milliseconds 800
    [void](Start-Portable -EnvBlock $cleanEnv -ExtraArgs '')
    $d = (Get-Date).AddSeconds(90)
    while ((Get-Date) -lt $d) { Start-Sleep -Milliseconds 100; if ((Get-AppWindows).Count -gt 0) { break } }
    $a1 = (Get-AppProcesses).Count; $w1 = (Get-AppWindows).Count
    [void](Start-Portable -EnvBlock $cleanEnv -ExtraArgs '')
    Start-Sleep -Seconds 10
    $a2 = (Get-AppProcesses).Count; $w2 = (Get-AppWindows).Count
    $evidence.repeatLaunch = [ordered]@{
        procsAfterFirst = $a1; windowsAfterFirst = $w1
        procsAfterSecond = $a2; windowsAfterSecond = $w2
        bundledHelpersAfterSecond = (Get-BundledCefHelpers).Count
        note = 'procs/windows 都变 2 = 没有单实例锁；CEF 默认 root_cache_path=%TEMP% 会让两个实例共享同一个浏览器 profile'
    }
    Write-Host ("  第一次: 进程 {0} / 窗口 {1}；第二次后: 进程 {2} / 窗口 {3}" -f $a1, $w1, $a2, $w2)
    Stop-OwnApp; Start-Sleep -Milliseconds 1500
    $evidence.repeatLaunch['helpersAfterKillAll'] = (Get-BundledCefHelpers).Count
}

# ═════════════════════════════════════════════════════════════════════════════
# 6. 强杀 + 重开
# ═════════════════════════════════════════════════════════════════════════════
if (-not ($Skip -contains 'ForceKill' -or $Skip -contains 'All')) {
    Write-Host "`n[6/7] 强杀（taskkill /F /T）后重开" -ForegroundColor Cyan
    [void](Start-Portable -EnvBlock $cleanEnv -ExtraArgs '')
    $d = (Get-Date).AddSeconds(120)
    while ((Get-Date) -lt $d) { Start-Sleep -Milliseconds 100; if ((Get-AppWindows).Count -gt 0 -and (Get-BundledCefHelpers).Count -gt 0) { break } }
    $before = (Get-BundledCefHelpers).Count
    Stop-OwnApp
    Start-Sleep -Milliseconds 2500
    $orphans = @(Get-BundledCefHelpers)
    $evidence.forceKill = [ordered]@{
        helpersBeforeKill = $before
        orphanHelpersAfterKill = $orphans.Count
        orphanTypes = @($orphans | ForEach-Object { [regex]::Match($_.CommandLine, '--type=([\w-]+)').Groups[1].Value })
    }
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    [void](Start-Portable -EnvBlock $cleanEnv -ExtraArgs '')
    $d = (Get-Date).AddSeconds(120)
    $reWin = $null; $reHelper = $null
    while ((Get-Date) -lt $d) {
        Start-Sleep -Milliseconds 100
        $ms = [int]$sw.ElapsedMilliseconds
        if ($null -eq $reWin -and (Get-AppWindows).Count -gt 0) { $reWin = $ms }
        if ($null -eq $reHelper -and (Get-BundledCefHelpers).Count -gt 0) { $reHelper = $ms }
        if ($null -ne $reWin -and $null -ne $reHelper) { break }
    }
    Start-Sleep -Seconds 2
    $shot = $null
    $wins = Get-AppWindows
    if ($wins.Count -gt 0) {
        [void][SmPkgW32]::SetForegroundWindow($wins[0].MainWindowHandle)
        Start-Sleep -Milliseconds 400
        $shot = Join-Path $OutDir 'relaunch-after-kill.png'
        $null = Save-WindowShot -Hwnd $wins[0].MainWindowHandle -Path $shot
    }
    $evidence.forceKill['relaunchWindowMs'] = $reWin
    $evidence.forceKill['relaunchCefHelperMs'] = $reHelper
    $evidence.forceKill['relaunchWorks'] = [bool]($null -ne $reWin -and $null -ne $reHelper)
    $evidence.forceKill['relaunchScreenshot'] = $shot
    Write-Host ("  强杀前 helper {0} 个；强杀后孤儿 {1} 个" -f $before, $orphans.Count)
    Write-Host ("  重开: 窗口 {0} ms / CEF {1} ms -> {2}" -f $reWin, $reHelper, $evidence.forceKill['relaunchWorks'])
    $c = Close-OwnApp
    Start-Sleep -Milliseconds 1500
    $evidence.forceKill['helpersAfterFinalClose'] = (Get-BundledCefHelpers).Count
}

# ═════════════════════════════════════════════════════════════════════════════
# 7. 结论
# ═════════════════════════════════════════════════════════════════════════════
Write-Host "`n[7/7] 结论" -ForegroundColor Cyan
Stop-OwnApp
$endHelpers = (Get-BundledCefHelpers).Count
$v = $evidence.verdict
$v['noJavaInCleanPath'] = -not $ev['javaExeInCleanPath']
$v['noJavaHomeInCleanEnv'] = -not $ev['javaHomeInCleanEnv']
$v['cleanProfileStartedEmpty'] = -not $ev['cleanProfileHadCef']
$v['bundledRuntimePresent'] = [bool]($audit['bundledJvmDll'] -and $audit['bundledJavaDll'])
$v['bundledCefComplete'] = [bool]($audit['cefHasInstallLock'] -and $audit['cefHasBuildMeta'] -and $audit['cefHasLibcef'])
$v['diagClisAbsent'] = [bool]($audit['diagCliCount'] -eq 0)
$v['windowAppeared'] = [bool]($null -ne $first.tWindowMs)
$v['cefStartedFromBundle'] = [bool]($null -ne $first.tCefHelperMs -and (Test-OwnPath $first.helperExePath))
$v['usedBundledCefOnly'] = -not $first.cleanProfileHasCef
$v['realProfileCefUntouched'] = [bool]$ev['realProfileCefUntouched']
$v['helpersZeroAfterExit'] = [bool]$evidence.lifecycle['allClean']
$v['helpersZeroAtEnd'] = [bool]($endHelpers -eq 0)
$v['screenshotCount'] = (Get-ChildItem -LiteralPath $OutDir -Filter '*.png' -File).Count
$v['pass'] = [bool](
    $v['noJavaInCleanPath'] -and $v['bundledRuntimePresent'] -and $v['bundledCefComplete'] -and
    $v['windowAppeared'] -and $v['cefStartedFromBundle'] -and $v['usedBundledCefOnly'] -and
    $v['screenshotCount'] -gt 0
)

$evidence.finishedAt = (Get-Date).ToString('o')
$jsonPath = Join-Path $OutDir 'clean-env.json'
$evidence | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $jsonPath -Encoding utf8
Write-Host ("  pass = {0}" -f $v['pass']) -ForegroundColor $(if ($v['pass']) { 'Green' } else { 'Red' })
$v.GetEnumerator() | ForEach-Object { Write-Host ("    {0,-26} {1}" -f $_.Key, $_.Value) }
Write-Host ("  证据: {0}" -f $jsonPath)
exit 0
