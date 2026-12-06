<#
.SYNOPSIS
  生成「免安装、自带 CEF、完全离线可启动」的 Windows 便携版 zip。

.DESCRIPTION
  流程：
    1. 校验 packaging/cef-cache（fetch-cef.ps1 的产物，76 文件 / ~310 MB）
    2. 用 Gradle `createDistributable` 产出 app image
       （jlink/jpackage 在**中文路径**下会静默失败，所以默认镜像到 ASCII 目录
         C:\sm19pkg\ktsrc 再构建；-BuildRoot 可改，-InPlace 可直接在工程里构建）
    3. 把 cef-cache 塞进 image 旁的 localappdata\SuperMemoKotlin\cef
    4. 生成启动器 SuperMemoKotlin-portable.cmd（把 LOCALAPPDATA 重定向到包内，
       使 JcefReaderBackend.defaultInstallDir() 命中的就是包内 cef；不需要改源码）
    5. zip 到 dist\，并校验 zip 里含 cef 与 install.lock

  目录形态：
    SuperMemoKotlin-1.0.0-portable\
      SuperMemoKotlin.exe             jpackage launcher
      app\  runtime\                  应用 jar 与私有 JRE（用户机不需要装 Java）
      localappdata\SuperMemoKotlin\cef\   310 MB CEF natives（自带）
      localappdata\CEF\User Data\         首次运行时生成的浏览器 profile
      SuperMemoKotlin-portable.cmd    唯一推荐入口
      README.txt

.PARAMETER ProjectDir
  Kotlin 工程目录，默认 <repo>\kotlin

.PARAMETER BuildRoot
  ASCII 构建目录（默认 C:\sm19pkg\ktsrc）。脚本会 robocopy 源码过去再构建。
  传空字符串或 -InPlace 表示在原地构建（路径含中文时 jlink/jpackage 会失败）。

.PARAMETER CefCache
  CEF natives 缓存目录，默认 <repo>\packaging\cef-cache

.PARAMETER Dist
  产物目录，默认 <repo>\dist

.PARAMETER KillRunning
  构建前强杀 SuperMemoKotlin.exe / 占用 build/libs 的 java 进程（原地构建时才需要）

.PARAMETER NoZip
  只生成目录，不压 zip（调试用）

.PARAMETER DeployDir
  构建完把这个包**直接镜像到**这个目录（默认 C:\SuperMemoKotlin），
  使「打包」与「用户机器上那份」保持同一个动作 —— 避免改完代码忘了部署，
  用户打开的还是旧版。传空字符串 '' 表示不部署。
#>
[CmdletBinding()]
param(
    [string]$ProjectDir,
    [string]$BuildRoot = 'C:\sm19pkg\ktsrc',
    [string]$CefCache,
    [string]$Dist,
    [string]$Version = '1.0.0',
    [string]$JavaHome = '',
    [string]$GradleExe = '',
    [string]$ProxyHost = '127.0.0.1',
    [int]$ProxyPort = 10808,
    [string]$DeployDir = 'C:\SuperMemoKotlin',
    [switch]$UseProxy,
    [switch]$Offline,
    [switch]$InPlace,
    [switch]$SkipGradle,
    [switch]$KillRunning,
    [switch]$KeepDiag,
    [switch]$NoZip,
    [switch]$NoDeploy
)

$ErrorActionPreference = 'Stop'
$script:RepoRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
if (-not $ProjectDir) { $ProjectDir = Join-Path $script:RepoRoot 'kotlin' }
if (-not $CefCache)   { $CefCache   = Join-Path $script:RepoRoot 'packaging\cef-cache' }
if (-not $Dist)       { $Dist       = Join-Path $script:RepoRoot 'dist' }
$stageRoot = 'C:\sm19pkg\stage'
$pkgName   = 'SuperMemoKotlin'
$stageName = "$pkgName-$Version-portable"
$stage     = Join-Path $stageRoot $stageName

function Remove-DiagClasses {
    <#
      从 app image 的应用 jar 里删掉诊断 / 一次性 CLI 的 class。
      对应 PACKAGING_JCEF.md 第 6 节 recommend 的 build.gradle.kts exclude ——
      在 lead 采纳那条 diff 之前，这里做同样的兜底，保证产物干净。
    #>
    param([string]$ImageDir)
    $jar = Get-ChildItem -LiteralPath (Join-Path $ImageDir 'app') -Filter 'supermemo-replica-*.jar' -File -ErrorAction SilentlyContinue |
        Select-Object -First 1
    if (-not $jar) { throw "找不到应用 jar: $ImageDir\app\supermemo-replica-*.jar" }
    Add-Type -AssemblyName System.IO.Compression -ErrorAction SilentlyContinue
    Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
    $removed = 0
    $fs = [System.IO.File]::Open($jar.FullName, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite)
    try {
        $za = New-Object System.IO.Compression.ZipArchive($fs, [System.IO.Compression.ZipArchiveMode]::Update)
        try {
            $targets = @($za.Entries | Where-Object {
                    $_.FullName -match '^com/supermemo/(tools|audit)/' -and -not $_.FullName.EndsWith('/')
                })
            foreach ($e in $targets) { $e.Delete(); $removed++ }
        } finally { $za.Dispose() }
    } finally { $fs.Dispose() }
    return [pscustomobject]@{ jar = $jar.FullName; removed = $removed }
}

function Get-DirStats {    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return [pscustomobject]@{ files = 0; bytes = 0; mb = 0 } }
    $f = Get-ChildItem -LiteralPath $Path -Recurse -File -ErrorAction SilentlyContinue
    $b = ($f | Measure-Object -Property Length -Sum).Sum
    if (-not $b) { $b = 0 }
    [pscustomobject]@{ files = @($f).Count; bytes = $b; mb = [math]::Round($b / 1MB, 1) }
}

function Resolve-JavaHome {
    param([string]$Hint)
    $cands = @()
    if ($Hint) { $cands += $Hint }
    if ($env:JAVA_HOME) { $cands += $env:JAVA_HOME }
    $cands += 'F:\Tools\jdk-21'
    $cands += (Get-ChildItem 'C:\Program Files\Microsoft' -Directory -Filter 'jdk-*' -ErrorAction SilentlyContinue | ForEach-Object FullName)
    $cands += (Get-ChildItem 'C:\Program Files\Eclipse Adoptium' -Directory -Filter 'jdk-*' -ErrorAction SilentlyContinue | ForEach-Object FullName)
    foreach ($c in $cands) {
        if ($c -and (Test-Path -LiteralPath (Join-Path $c 'bin\jpackage.exe'))) { return $c }
    }
    throw "找不到带 jpackage 的 JDK（17+）。用 -JavaHome 指定。"
}

function Resolve-Gradle {
    param([string]$Hint)
    if ($Hint) { if (Test-Path -LiteralPath $Hint) { return $Hint } else { throw "gradle 不存在: $Hint" } }
    $dists = Join-Path $env:USERPROFILE '.gradle\wrapper\dists'
    $hit = Get-ChildItem -LiteralPath $dists -Recurse -Filter 'gradle.bat' -File -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -match 'gradle-8\.\d+\\bin\\gradle\.bat$' } | Select-Object -First 1
    if ($hit) { return $hit.FullName }
    $cmd = Get-Command gradle -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    throw "找不到 gradle.bat（也没在 PATH 上）"
}

Write-Host "== build-portable ==" -ForegroundColor Cyan
Write-Host "  project   : $ProjectDir"
Write-Host "  buildRoot : $(if ($InPlace) { '<in place>' } else { $BuildRoot })"
Write-Host "  cefCache  : $CefCache"
Write-Host "  dist      : $Dist"

# ── 1. 校验 CEF 缓存 ───────────────────────────────────────────────────────────
$fetch = Join-Path $script:RepoRoot 'packaging\fetch-cef.ps1'
if (-not (Test-Path -LiteralPath $CefCache)) {
    Write-Host "  cef-cache 不存在，先跑 fetch-cef.ps1 ..." -ForegroundColor Yellow
    & $fetch -DestDir $CefCache
    if ($LASTEXITCODE -ne 0) { throw "fetch-cef.ps1 失败 (rc=$LASTEXITCODE)" }
}
& $fetch -DestDir $CefCache -Check | Out-Host
if ($LASTEXITCODE -ne 0) { throw "cef-cache 校验失败，先修好再打包" }
$cefStats = Get-DirStats -Path $CefCache
Write-Host ("  cef cache: {0} 文件 / {1} MB（含 MANIFEST.json；包里发 76 个）" -f $cefStats.files, $cefStats.mb) -ForegroundColor Green

# ── 2. 构建 app image ──────────────────────────────────────────────────────────
$buildDir = if ($InPlace) { $ProjectDir } else { $BuildRoot }
$imagePath = Join-Path $buildDir "build\compose\binaries\main\app\$pkgName"

if (-not $SkipGradle) {
    if ($KillRunning) {
        Get-Process -Name $pkgName -ErrorAction SilentlyContinue | ForEach-Object {
            Write-Host "  kill SuperMemoKotlin pid=$($_.Id)" -ForegroundColor Yellow
            Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue
        }
        Start-Sleep -Milliseconds 800
    }

    if (-not $InPlace) {
        Write-Host "  镜像源码 -> $BuildRoot" -ForegroundColor Cyan
        New-Item -ItemType Directory -Path $BuildRoot -Force | Out-Null
        $null = robocopy (Join-Path $ProjectDir 'src') (Join-Path $BuildRoot 'src') /MIR /NFL /NDL /NJH /NJS /NP /R:2 /W:2
        if ($LASTEXITCODE -ge 8) { throw "robocopy src 失败 rc=$LASTEXITCODE" }
        Copy-Item (Join-Path $ProjectDir 'build.gradle.kts'), (Join-Path $ProjectDir 'settings.gradle.kts'), (Join-Path $ProjectDir 'gradle.properties') -Destination $BuildRoot -Force
        # 复用已下载的 WiX（打包 MSI 用；纯 app image 不需要）
        $wix = Join-Path $ProjectDir 'build\wix311'
        if ((Test-Path -LiteralPath $wix) -and -not (Test-Path -LiteralPath (Join-Path $BuildRoot 'build\wix311'))) {
            New-Item -ItemType Directory -Path (Join-Path $BuildRoot 'build') -Force | Out-Null
            $null = robocopy $wix (Join-Path $BuildRoot 'build\wix311') /MIR /NFL /NDL /NJH /NJS /NP /R:2 /W:2
        }
    }

    $jh = Resolve-JavaHome -Hint $JavaHome
    $gradle = Resolve-Gradle -Hint $GradleExe
    Write-Host "  javaHome  : $jh"
    Write-Host "  gradle    : $gradle"

    $env:JAVA_HOME = $jh
    $gradleArgs = @('createDistributable', '--no-daemon')
    if ($Offline) { $gradleArgs += '--offline' }
    if ($UseProxy) {
        $gradleArgs += @(
            "-Dhttps.proxyHost=$ProxyHost", "-Dhttps.proxyPort=$ProxyPort",
            "-Dhttp.proxyHost=$ProxyHost",  "-Dhttp.proxyPort=$ProxyPort",
            "-DsocksProxyHost=$ProxyHost",  "-DsocksProxyPort=$ProxyPort"
        )
    }
    $log = Join-Path $stageRoot "build-portable-gradle.log"
    New-Item -ItemType Directory -Path $stageRoot -Force | Out-Null
    Push-Location $buildDir
    try {
        & $gradle @gradleArgs 2>&1 | Tee-Object -FilePath $log | Out-Host
    } finally {
        Pop-Location
    }
    if ($LASTEXITCODE -ne 0) { throw "gradle createDistributable 失败 (rc=$LASTEXITCODE)，日志: $log" }
}

if (-not (Test-Path -LiteralPath (Join-Path $imagePath "$pkgName.exe"))) {
    throw "找不到 app image: $imagePath（先去掉 -SkipGradle 构建一次）"
}

# ── 3. 组装 stage ─────────────────────────────────────────────────────────────
Write-Host "  组装 stage: $stage" -ForegroundColor Cyan
if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
New-Item -ItemType Directory -Path $stage -Force | Out-Null
$diagStrip = $null
if (-not $KeepDiag) {
    $diagStrip = Remove-DiagClasses -ImageDir $imagePath
    Write-Host ("  诊断 CLI 兜底清理: 从 {0} 里删掉 {1} 个 class（-KeepDiag 可保留）" -f `
        (Split-Path -Leaf $diagStrip.jar), $diagStrip.removed) -ForegroundColor Yellow
}

$null = robocopy $imagePath $stage /MIR /NFL /NDL /NJH /NJS /NP /R:2 /W:2
if ($LASTEXITCODE -ge 8) { throw "robocopy image 失败 rc=$LASTEXITCODE" }

$cefTarget = Join-Path $stage 'localappdata\SuperMemoKotlin\cef'
New-Item -ItemType Directory -Path $cefTarget -Force | Out-Null
# /XF MANIFEST.json：校验清单只留在 packaging/cef-cache，不随包发出去
$null = robocopy $CefCache $cefTarget /MIR /XF MANIFEST.json /NFL /NDL /NJH /NJS /NP /R:2 /W:2
if ($LASTEXITCODE -ge 8) { throw "robocopy cef 失败 rc=$LASTEXITCODE" }
# 空文件保险：install.lock 丢了 CEF 会被判定为「未安装」而整目录重下
$lock = Join-Path $cefTarget 'install.lock'
if (-not (Test-Path -LiteralPath $lock)) { New-Item -ItemType File -Path $lock -Force | Out-Null }
if (-not (Test-Path -LiteralPath (Join-Path $cefTarget 'build_meta.json'))) { throw "包的 cef 缺 build_meta.json" }

# ── 4. 启动器 / README ────────────────────────────────────────────────────────
$cmdPath = Join-Path $stage "$pkgName-portable.cmd"
$cmdLines = @(
    '@echo off'
    'setlocal'
    'rem ---------------------------------------------------------------'
    'rem  SuperMemoKotlin portable launcher (generated by packaging/build-portable.ps1)'
    'rem'
    'rem  Why LOCALAPPDATA is redirected:'
    'rem    JcefReaderBackend.defaultInstallDir() resolves to'
    'rem      %LOCALAPPDATA%\SuperMemoKotlin\cef'
    'rem    so pointing LOCALAPPDATA at this folder makes the bundled'
    'rem      localappdata\SuperMemoKotlin\cef  the CEF install dir:'
    'rem    no first-run 310 MB download, no writes outside this folder.'
    'rem ---------------------------------------------------------------'
    'set "APPDIR=%~dp0"'
    'if not exist "%APPDIR%localappdata\SuperMemoKotlin\cef\install.lock" ('
    '  echo [ERROR] bundled CEF not found under:'
    '  echo         "%APPDIR%localappdata\SuperMemoKotlin\cef"'
    '  echo         Re-extract the WHOLE zip; do not copy the .exe alone.'
    '  pause'
    '  exit /b 2'
    ')'
    'if not exist "%APPDIR%localappdata\Temp" mkdir "%APPDIR%localappdata\Temp" >nul 2>nul'
    'set "LOCALAPPDATA=%APPDIR%localappdata"'
    'set "TEMP=%APPDIR%localappdata\Temp"'
    'set "TMP=%TEMP%"'
    'start "" "%APPDIR%SuperMemoKotlin.exe" %*'
    'exit /b 0'
)
Set-Content -LiteralPath $cmdPath -Value $cmdLines -Encoding ascii

$readme = @(
    "SuperMemo Kotlin 迁移版 —— Windows 便携版 $Version"
    ''
    '【怎么启动】'
    "  双击 $pkgName-portable.cmd   （推荐；会创建数据目录并启动）"
    ''
    '【为什么不要直接双击 exe】'
    '  exe（jpackage launcher）只看 %LOCALAPPDATA%\SuperMemoKotlin\cef。'
    '  用 .cmd 启动时 LOCALAPPDATA 被指到本目录下的 localappdata\，'
    '  于是自带的 CEF（本目录 localappdata\SuperMemoKotlin\cef，310 MB）被直接使用，'
    '  第一次运行也不会联网下载 Chromium。'
    '  直接双击 exe 则会去 %LOCALAPPDATA% 找 CEF，没有就尝试下载 310 MB。'
    ''
    '【自带什么】'
    '  runtime\                        私有 JRE（本机不需要安装 Java）'
    '  app\                            应用 jar 与 skiko 等依赖'
    '  localappdata\SuperMemoKotlin\cef\  Chromium 内核（JCEF 135.0.20，76 个文件）'
    ''
    '【数据在哪】'
    '  设置/样式/词典：%APPDATA%\SuperMemoKotlin\（跟随 Windows 用户，不在包内）'
    '  浏览器缓存：    本目录 localappdata\CEF\User Data\'
    '  集合（.Kno）：  你自己选的位置，不在包内'
    ''
    '【升级】'
    '  整个目录替换即可；不要只换 exe。'
    ''
    '【卸载】'
    '  删掉整个目录即可，注册表里没有写入。'
)
Set-Content -LiteralPath (Join-Path $stage 'README.txt') -Value $readme -Encoding utf8

# ── 5. 体积明细 ───────────────────────────────────────────────────────────────
$sAll    = Get-DirStats -Path $stage
$sApp    = Get-DirStats -Path (Join-Path $stage 'app')
$sRuntime= Get-DirStats -Path (Join-Path $stage 'runtime')
$sCef    = Get-DirStats -Path $cefTarget
$sRest   = [pscustomobject]@{ files = $sAll.files - $sApp.files - $sRuntime.files - $sCef.files; mb = [math]::Round($sAll.mb - $sApp.mb - $sRuntime.mb - $sCef.mb, 1) }
Write-Host ''
Write-Host '  ── 体积明细（stage）──' -ForegroundColor Cyan
Write-Host ("  app     : {0,7} MB / {1,4} files" -f $sApp.mb, $sApp.files)
Write-Host ("  runtime : {0,7} MB / {1,4} files" -f $sRuntime.mb, $sRuntime.files)
Write-Host ("  cef     : {0,7} MB / {1,4} files" -f $sCef.mb, $sCef.files)
Write-Host ("  other   : {0,7} MB / {1,4} files" -f $sRest.mb, $sRest.files)
Write-Host ("  TOTAL   : {0,7} MB / {1,4} files" -f $sAll.mb, $sAll.files) -ForegroundColor Green

$result = [ordered]@{
    builtAt = (Get-Date).ToString('o')
    version = $Version
    stageDir = $stage
    appImageSource = $imagePath
    sizesMB = [ordered]@{ app = $sApp.mb; runtime = $sRuntime.mb; cef = $sCef.mb; other = $sRest.mb; total = $sAll.mb }
    files = [ordered]@{ app = $sApp.files; runtime = $sRuntime.files; cef = $sCef.files; total = $sAll.files }
    cefReleaseTag = (Get-Content -LiteralPath (Join-Path $cefTarget 'build_meta.json') -Raw | ConvertFrom-Json).release_tag
}

# ── 6. zip ────────────────────────────────────────────────────────────────────
if (-not (Test-Path -LiteralPath $Dist)) { New-Item -ItemType Directory -Path $Dist -Force | Out-Null }
if (-not $NoZip) {
    $zip = Join-Path $Dist "$pkgName-$Version-portable-cef.zip"
    if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip -Force }
    Write-Host "  压缩 -> $zip" -ForegroundColor Cyan
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    Add-Type -AssemblyName System.IO.Compression -ErrorAction SilentlyContinue
    Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
    # 不用 ZipFile.CreateFromDirectory：.NET Framework 会写出**反斜杠**分隔的条目名
    # （zip 规范要求 '/'），别的解压器容易踩坑。这里逐条写，条目名自己用 '/'。
    $fs = [System.IO.File]::Open($zip, [System.IO.FileMode]::Create, [System.IO.FileAccess]::Write)
    $za = New-Object System.IO.Compression.ZipArchive($fs, [System.IO.Compression.ZipArchiveMode]::Create)
    try {
        $prefix = "$stageName/"
        foreach ($f in (Get-ChildItem -LiteralPath $stage -Recurse -File | Sort-Object FullName)) {
            $rel = $f.FullName.Substring($stage.Length + 1).Replace('\', '/')
            [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
                $za, $f.FullName, ($prefix + $rel), [System.IO.Compression.CompressionLevel]::Optimal)
        }
    } finally {
        $za.Dispose()
        $fs.Dispose()
    }
    $sw.Stop()
    $zi = Get-Item -LiteralPath $zip
    Write-Host ("  zip     : {0} MB（压缩 {1:N1}s，比 stage 小 {2:P0}）" -f `
        [math]::Round($zi.Length / 1MB, 1), $sw.Elapsed.TotalSeconds, (1 - $zi.Length / $sAll.bytes)) -ForegroundColor Green

    # 校验 zip：cef 关键文件必须在里面
    $za = [System.IO.Compression.ZipFile]::OpenRead($zip)
    try {
        $names = $za.Entries | ForEach-Object { $_.FullName }
        $need = @(
            "$stageName/SuperMemoKotlin.exe",
            "$stageName/app/SuperMemoKotlin.cfg",
            "$stageName/runtime/release",
            "$stageName/runtime/bin/server/jvm.dll",
            "$stageName/runtime/bin/java.dll",
            "$stageName/localappdata/SuperMemoKotlin/cef/install.lock",
            "$stageName/localappdata/SuperMemoKotlin/cef/build_meta.json",
            "$stageName/localappdata/SuperMemoKotlin/cef/libcef.dll",
            "$stageName/localappdata/SuperMemoKotlin/cef/jcef_helper.exe",
            "$stageName/SuperMemoKotlin-portable.cmd"
        )
        $bad = @()
        foreach ($n in $need) {
            if ($names -notcontains $n) { $bad += $n }
        }
        # install.lock 是 0 字节文件：条目必须存在，但 Length 会是 0，这是对的
        Write-Host ("  zip 条目: {0}" -f $names.Count)
        if ($bad.Count -gt 0) {
            Write-Host "  [error] zip 缺条目:" -ForegroundColor Red
            $bad | ForEach-Object { Write-Host "          $_" -ForegroundColor Red }
            throw "zip 校验失败"
        }
        Write-Host "  zip 关键条目齐备 ✔" -ForegroundColor Green
    } finally { $za.Dispose() }
    $result.zipPath = $zip
    $result.zipBytes = $zi.Length
    $result.zipMB = [math]::Round($zi.Length / 1MB, 1)
}
$result | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $Dist 'portable-manifest.json') -Encoding utf8

# ─────────────────────────────────────────────────────────────
#  部署：镜像到 DeployDir，使「打包」= 「用户那份是最新的」
#
#  为什么要这一步：
#    之前打包只产出 dist\*.zip，用户那份 C:\SuperMemoKotlin 要另外手工解压。
#    结果就是「代码改了、包也打了、用户打开的还是旧版」。
#    现在构建完直接 /MIR 过去，同一个动作，不可能忘。
# ─────────────────────────────────────────────────────────────
if (-not $NoDeploy -and $DeployDir) {
    $builtAt = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    $info = [ordered]@{ version = $Version; builtAt = $builtAt; zip = (Split-Path -Leaf $zip) }
    $info | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $stage 'build-info.json') -Encoding utf8

    Write-Host "  部署 -> $DeployDir" -ForegroundColor Cyan
    # 正在运行的实例会锁住文件，先结束
    Get-Process -Name 'SuperMemoKotlin', 'jcef_helper' -ErrorAction SilentlyContinue |
        ForEach-Object { try { $_.Kill() } catch {} }
    Start-Sleep -Milliseconds 1200

    $target = Join-Path $DeployDir $stageName
    New-Item -ItemType Directory -Path $DeployDir -Force | Out-Null
    if (Test-Path -LiteralPath $target) { Remove-Item -LiteralPath $target -Recurse -Force -ErrorAction SilentlyContinue }
    robocopy $stage $target /MIR /NFL /NDL /NJH /NJS /NP | Out-Null
    if ($LASTEXITCODE -ge 8) {
        Write-Host "  [error] robocopy 失败 (exit $LASTEXITCODE)" -ForegroundColor Red
        throw "部署失败"
    }

    # 顶层入口（固定名字，重建后路径不变）
    $launcher = Join-Path $DeployDir '启动 SuperMemo.cmd'
    @"
@echo off
rem  SuperMemo Kotlin 便携版启动入口（固定位置，重建包后仍在这里）
rem  由 packaging\build-portable.ps1 自动生成 —— 每次打包都会覆盖到最新版
cd /d "%~dp0$stageName"
call "SuperMemoKotlin-portable.cmd" %*
"@ | Out-File -LiteralPath $launcher -Encoding OEM

    Write-Host "  ✔ 已部署，构建时间 $builtAt" -ForegroundColor Green
    Write-Host "    入口: $launcher" -ForegroundColor Green
}

Write-Host "  完成。" -ForegroundColor Green
exit 0
