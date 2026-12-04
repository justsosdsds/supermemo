<#
.SYNOPSIS
  生成 Windows MSI 安装包（可选把 CEF natives 一起打进安装目录）。

.DESCRIPTION
  两种打法：

  -Method Jpackage（默认，可 -WithCef）
      1. Gradle createDistributable 产出 app image
      2. 把 cef-cache 拷到 <image>\cef   ← 方案 A 的正式路径
      3. 用 jpackage --app-image 打 MSI（WiX 用工程已下载的 build\wix311，不联网）
     MSI 里因此自带 310 MB CEF，安装后 <安装目录>\cef 完整。

  -Method Gradle
      直接 `gradle packageMsi`（Compose 插件原生路径，含它自己的 WiX 参数）。
      这条路径**不会**带 CEF（Compose 的 app image 里没有 cef 目录），
      装完仍需首次运行下载 310 MB —— 除非 build.gradle.kts 按报告里的 diff 改了。

  重要：无论哪种打法，程序运行时是否真的用 <安装目录>\cef，
  取决于 JcefReaderBackend.defaultInstallDir()。当前源码固定返回
  %LOCALAPPDATA%\SuperMemoKotlin\cef，所以「MSI 自带 CEF 即刻生效」还需要
  报告 PACKAGING_JCEF.md 第 6 节给出的那 8 行源码改动。
  便携版 zip 不依赖这个改动（用启动器重定向 LOCALAPPDATA 绕过）。

.PARAMETER WithCef
  把 cef-cache 打进 MSI（-Method Jpackage 时默认开启；-NoCef 关闭）

.PARAMETER Method
  Jpackage | Gradle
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
    [switch]$UseProxy,
    [switch]$Offline,
    [switch]$InPlace,
    [switch]$SkipGradle,
    [switch]$KillRunning,
    [switch]$NoCef,
    [ValidateSet('Jpackage', 'Gradle')]
    [string]$Method = 'Jpackage'
)

$ErrorActionPreference = 'Stop'
$script:RepoRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
if (-not $ProjectDir) { $ProjectDir = Join-Path $script:RepoRoot 'kotlin' }
if (-not $CefCache)   { $CefCache   = Join-Path $script:RepoRoot 'packaging\cef-cache' }
if (-not $Dist)       { $Dist       = Join-Path $script:RepoRoot 'dist' }
$pkgName = 'SuperMemoKotlin'
$workRoot = 'C:\sm19pkg\stage'

function Get-DirStats {
    param([string]$Path)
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
    foreach ($c in $cands) { if ($c -and (Test-Path -LiteralPath (Join-Path $c 'bin\jpackage.exe'))) { return $c } }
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
    throw "找不到 gradle.bat"
}

Write-Host "== build-installer ==" -ForegroundColor Cyan
Write-Host "  method    : $Method"
Write-Host "  withCef   : $(-not $NoCef)"
$buildDir = if ($InPlace) { $ProjectDir } else { $BuildRoot }
$imagePath = Join-Path $buildDir "build\compose\binaries\main\app\$pkgName"
$jh = Resolve-JavaHome -Hint $JavaHome
$gradle = Resolve-Gradle -Hint $GradleExe
Write-Host "  javaHome  : $jh"
if (-not (Test-Path -LiteralPath $Dist)) { New-Item -ItemType Directory -Path $Dist -Force | Out-Null }
New-Item -ItemType Directory -Path $workRoot -Force | Out-Null

if ($KillRunning) {
    Get-Process -Name $pkgName -ErrorAction SilentlyContinue | ForEach-Object {
        Write-Host "  kill SuperMemoKotlin pid=$($_.Id)" -ForegroundColor Yellow
        Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue
    }
    Start-Sleep -Milliseconds 800
}

function Invoke-GradleBuild {
    param([string]$Task)
    if (-not $InPlace) {
        Write-Host "  镜像源码 -> $BuildRoot" -ForegroundColor Cyan
        New-Item -ItemType Directory -Path $BuildRoot -Force | Out-Null
        $null = robocopy (Join-Path $ProjectDir 'src') (Join-Path $BuildRoot 'src') /MIR /NFL /NDL /NJH /NJS /NP /R:2 /W:2
        if ($LASTEXITCODE -ge 8) { throw "robocopy src rc=$LASTEXITCODE" }
        Copy-Item (Join-Path $ProjectDir 'build.gradle.kts'), (Join-Path $ProjectDir 'settings.gradle.kts'), (Join-Path $ProjectDir 'gradle.properties') -Destination $BuildRoot -Force
        $wix = Join-Path $ProjectDir 'build\wix311'
        if ((Test-Path -LiteralPath $wix) -and -not (Test-Path -LiteralPath (Join-Path $BuildRoot 'build\wix311'))) {
            New-Item -ItemType Directory -Path (Join-Path $BuildRoot 'build') -Force | Out-Null
            $null = robocopy $wix (Join-Path $BuildRoot 'build\wix311') /MIR /NFL /NDL /NJH /NJS /NP /R:2 /W:2
        }
    }
    $env:JAVA_HOME = $jh
    $gradleArgs = @($Task, '--no-daemon')
    if ($Offline) { $gradleArgs += '--offline' }
    if ($UseProxy) {
        $gradleArgs += @("-Dhttps.proxyHost=$ProxyHost", "-Dhttps.proxyPort=$ProxyPort",
                         "-Dhttp.proxyHost=$ProxyHost", "-Dhttp.proxyPort=$ProxyPort",
                         "-DsocksProxyHost=$ProxyHost", "-DsocksProxyPort=$ProxyPort")
    }
    $log = Join-Path $workRoot "gradle-$Task.log"
    Push-Location $buildDir
    try { & $gradle @gradleArgs 2>&1 | Tee-Object -FilePath $log | Out-Host } finally { Pop-Location }
    if ($LASTEXITCODE -ne 0) { throw "gradle $Task 失败 (rc=$LASTEXITCODE)，日志 $log" }
}

# ── Gradle 原生路径 ───────────────────────────────────────────────────────────
if ($Method -eq 'Gradle') {
    Invoke-GradleBuild -Task 'packageMsi'
    $msi = Get-ChildItem -LiteralPath (Join-Path $buildDir 'build\compose\binaries\main\msi') -Filter '*.msi' |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (-not $msi) { throw "packageMsi 没产出 msi" }
    $out = Join-Path $Dist "$pkgName-$Version.msi"
    Copy-Item -LiteralPath $msi.FullName -Destination $out -Force
    Write-Host ("  MSI: {0}  ({1} MB, 无 CEF)" -f $out, [math]::Round((Get-Item $out).Length / 1MB, 1)) -ForegroundColor Green
    exit 0
}

# ── Jpackage 路径（可带 CEF）─────────────────────────────────────────────────
if (-not $SkipGradle) { Invoke-GradleBuild -Task 'createDistributable' }
if (-not (Test-Path -LiteralPath (Join-Path $imagePath "$pkgName.exe"))) {
    throw "找不到 app image: $imagePath"
}

if (-not $NoCef) {
    $fetch = Join-Path $script:RepoRoot 'packaging\fetch-cef.ps1'
    & $fetch -DestDir $CefCache -Check | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "cef-cache 校验失败" }
    $cefDst = Join-Path $imagePath 'cef'
    Write-Host "  注入 CEF -> $cefDst" -ForegroundColor Cyan
    if (Test-Path -LiteralPath $cefDst) { Remove-Item -LiteralPath $cefDst -Recurse -Force }
    New-Item -ItemType Directory -Path $cefDst -Force | Out-Null
    $null = robocopy $CefCache $cefDst /MIR /XF MANIFEST.json /NFL /NDL /NJH /NJS /NP /R:2 /W:2
    if ($LASTEXITCODE -ge 8) { throw "robocopy cef rc=$LASTEXITCODE" }
    if (-not (Test-Path -LiteralPath (Join-Path $cefDst 'install.lock'))) {
        New-Item -ItemType File -Path (Join-Path $cefDst 'install.lock') -Force | Out-Null
    }
    $s = Get-DirStats -Path $cefDst
    Write-Host ("  cef in image: {0} 文件 / {1} MB" -f $s.files, $s.mb) -ForegroundColor Green
}

# WiX：jpackage 通过 PATH 找 candle.exe / light.exe
$wixDir = Join-Path $buildDir 'build\wix311'
if (-not (Test-Path -LiteralPath (Join-Path $wixDir 'candle.exe'))) { $wixDir = Join-Path $ProjectDir 'build\wix311' }
if (-not (Test-Path -LiteralPath (Join-Path $wixDir 'light.exe'))) {
    throw "找不到 WiX（candle.exe/light.exe）。先用 -Method Gradle 跑一次 packageMsi 让 Compose 下载 WiX，或把 WiX 放到 $wixDir"
}
Write-Host "  wix       : $wixDir"

$icon = Join-Path $ProjectDir 'src\main\resources\app.ico'
$msiOut = Join-Path $workRoot 'msi-out'
if (Test-Path -LiteralPath $msiOut) { Remove-Item -LiteralPath $msiOut -Recurse -Force }
New-Item -ItemType Directory -Path $msiOut -Force | Out-Null
$tmp = Join-Path $workRoot 'msi-tmp'
if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force }
New-Item -ItemType Directory -Path $tmp -Force | Out-Null

# 升级 UUID：固定值，保证后续版本能覆盖安装（换发行渠道才需要换）
$upgradeUuid = '9b3c5f41-6d0e-4f1a-9c2e-7a1f0f3e8b10'

$jpArgs = @(
    '--type', 'msi',
    '--app-image', $imagePath,
    '--name', $pkgName,
    '--app-version', $Version,
    '--vendor', 'SuperMemo Kotlin Migration',
    '--description', 'SuperMemo Kotlin 迁移版 —— 增量阅读与长期记忆',
    '--copyright', 'MIT',
    '--win-menu', '--win-menu-group', 'SuperMemo',
    '--win-shortcut',
    '--win-dir-chooser',
    '--win-per-user-install',
    '--win-upgrade-uuid', $upgradeUuid,
    '--dest', $msiOut,
    '--temp', $tmp,
    '--verbose'
)
if (Test-Path -LiteralPath $icon) { $jpArgs += @('--icon', $icon) }

$env:JAVA_HOME = $jh
$oldPath = $env:Path
$env:Path = "$wixDir;$oldPath"
$log = Join-Path $workRoot 'jpackage-msi.log'
Write-Host "  jpackage --type msi ..." -ForegroundColor Cyan
try {
    & (Join-Path $jh 'bin\jpackage.exe') @jpArgs 2>&1 | Tee-Object -FilePath $log | Out-Host
    $rc = $LASTEXITCODE
} finally {
    $env:Path = $oldPath
}
if ($rc -ne 0) { throw "jpackage 失败 rc=$rc，日志 $log" }

$msi = Get-ChildItem -LiteralPath $msiOut -Filter '*.msi' | Select-Object -First 1
if (-not $msi) { throw "jpackage 没产出 msi" }
$suffix = if ($NoCef) { '' } else { '-cef' }
$out = Join-Path $Dist "$pkgName-$Version$suffix.msi"
Copy-Item -LiteralPath $msi.FullName -Destination $out -Force
$imgStats = Get-DirStats -Path $imagePath
$z = Get-Item -LiteralPath $out
Write-Host ''
Write-Host ("  MSI        : {0}" -f $out) -ForegroundColor Green
Write-Host ("  体积       : {0} MB  (app image {1} MB, cef {2})" -f `
    [math]::Round($z.Length / 1MB, 1), $imgStats.mb, (-not $NoCef))
Write-Host ("  升级 UUID  : {0}" -f $upgradeUuid)

[ordered]@{
    builtAt = (Get-Date).ToString('o'); version = $Version; method = 'jpackage'
    withCef = (-not $NoCef); msi = $out; msiMB = [math]::Round($z.Length / 1MB, 1)
    imageMB = $imgStats.mb; upgradeUuid = $upgradeUuid; wix = $wixDir
} | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $Dist 'installer-manifest.json') -Encoding utf8
Write-Host "  完成。" -ForegroundColor Green
exit 0
