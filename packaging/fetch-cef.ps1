<#
.SYNOPSIS
  把 JCEF (CefSharp/CEF) natives 取到 packaging/cef-cache/，供离线打包使用。

.DESCRIPTION
  三种来源，按优先级：
    1. -SourceDir  指定的目录（默认 %LOCALAPPDATA%\SuperMemoKotlin\cef，
                   即 jcefmaven 首次运行下载后的缓存）
    2. -NativesJar 指定的 jcef-natives jar（maven 坐标
                   me.friwi:jcef-natives-windows-amd64:<tag>），从 jar 里解出 tar.gz 再解压
    3. 都没有则报错退出（本脚本**不做**联网下载；联网取件请用
       gradle 依赖解析或手工放一份缓存进 -SourceDir）

  产出：
    packaging/cef-cache/            76 个文件 / 约 310 MB
    packaging/cef-cache/MANIFEST.json  校验清单（文件数/字节数/sha256/release_tag）

  为什么必须带 install.lock 和 build_meta.json：
    jcefmaven 的 CefInstallationChecker.checkInstallation(dir) 要求目录里同时存在
    install.lock 与 build_meta.json，且 build_meta.json 的 release_tag 必须与
    classpath 里 jcef-api 的 /build_meta.json 一致。任意一条不满足，
    CefAppBuilder.install() 会**先删掉整个目录**再尝试联网下载（离线机即启动失败）。
    所以这两个文件是离线分发的命门，不能被 zip/拷贝步骤丢掉。

.PARAMETER SourceDir
  已有 CEF natives 缓存目录。默认 %LOCALAPPDATA%\SuperMemoKotlin\cef

.PARAMETER DestDir
  目标缓存目录。默认 <repo>/packaging/cef-cache

.PARAMETER Force
  目标已存在且校验通过时也重新复制

.PARAMETER Check
  只校验 DestDir（或 SourceDir），不复制
#>
[CmdletBinding()]
param(
    [string]$SourceDir = (Join-Path $env:LOCALAPPDATA 'SuperMemoKotlin\cef'),
    [string]$DestDir,
    [string]$NativesJar = '',
    [string]$ExpectedReleaseTag = '',
    [switch]$Force,
    [switch]$Check
)

$ErrorActionPreference = 'Stop'
$script:RepoRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
if (-not $DestDir) { $DestDir = Join-Path $script:RepoRoot 'packaging\cef-cache' }

# ── 判定一个目录是不是「jcefmaven 认可的已安装 bundle」──────────────────────────
function Test-CefBundle {
    param([string]$Dir)
    $r = [ordered]@{
        dir = $Dir; exists = $false; ok = $false; files = 0; bytes = 0;
        hasInstallLock = $false; hasBuildMeta = $false; releaseTag = '';
        missing = @(); problems = @()
    }
    if (-not (Test-Path -LiteralPath $Dir -PathType Container)) {
        $r.problems += 'directory not found'
        return [pscustomobject]$r
    }
    $r.exists = $true
    # MANIFEST.json 是本脚本自己写的校验清单，不算 bundle 内容
    $files = Get-ChildItem -LiteralPath $Dir -Recurse -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -ne 'MANIFEST.json' }
    $r.files = @($files).Count
    $r.bytes = ($files | Measure-Object -Property Length -Sum).Sum
    if (-not $r.bytes) { $r.bytes = 0 }

    $lock = Join-Path $Dir 'install.lock'
    $meta = Join-Path $Dir 'build_meta.json'
    $r.hasInstallLock = Test-Path -LiteralPath $lock -PathType Leaf
    $r.hasBuildMeta = Test-Path -LiteralPath $meta -PathType Leaf
    if (-not $r.hasInstallLock) { $r.problems += 'install.lock missing (jcefmaven will reinstall)' }
    if (-not $r.hasBuildMeta) { $r.problems += 'build_meta.json missing (jcefmaven will reinstall)' }
    if ($r.hasBuildMeta) {
        try {
            $m = Get-Content -LiteralPath $meta -Raw | ConvertFrom-Json
            $r.releaseTag = [string]$m.release_tag
        } catch {
            $r.problems += "build_meta.json unparsable: $($_.Exception.Message)"
        }
    }

    # 少任何一个，CEF 都起不来（缺 locales 只有 en-US 语言包问题，仍算可用）
    $required = @(
        'libcef.dll', 'jcef.dll', 'chrome_elf.dll', 'icudtl.dat',
        'resources.pak', 'chrome_100_percent.pak', 'chrome_200_percent.pak',
        'v8_context_snapshot.bin', 'jcef_helper.exe'
    )
    foreach ($f in $required) {
        if (-not (Test-Path -LiteralPath (Join-Path $Dir $f) -PathType Leaf)) { $r.missing += $f }
    }
    if ($r.missing.Count -gt 0) { $r.problems += ('missing: ' + ($r.missing -join ', ')) }
    if ($r.files -lt 70) { $r.problems += "file count $($r.files) < 70 (looks truncated)" }

    $r.ok = ($r.problems.Count -eq 0)
    return [pscustomobject]$r
}

# ── 从 classpath 的 jcef-api 读出「应该匹配」的 release_tag ────────────────────
function Get-ExpectedReleaseTag {
    $gradleHome = if ($env:GRADLE_USER_HOME) { $env:GRADLE_USER_HOME } else { Join-Path $env:USERPROFILE '.gradle' }
    $apiRoot = Join-Path $gradleHome 'caches\modules-2\files-2.1\me.friwi\jcef-api'
    if (-not (Test-Path -LiteralPath $apiRoot)) { return '' }
    $jar = Get-ChildItem -LiteralPath $apiRoot -Recurse -Filter '*.jar' -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -notlike '*-sources*' } | Select-Object -First 1
    if (-not $jar) { return '' }
    $tmp = Join-Path ([System.IO.Path]::GetTempPath()) ('jcefapi_' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $tmp -Force | Out-Null
    try {
        Copy-Item -LiteralPath $jar.FullName -Destination (Join-Path $tmp 'api.zip') -Force
        Expand-Archive -LiteralPath (Join-Path $tmp 'api.zip') -DestinationPath $tmp -Force
        $meta = Join-Path $tmp 'build_meta.json'
        if (Test-Path -LiteralPath $meta) {
            $m = Get-Content -LiteralPath $meta -Raw | ConvertFrom-Json
            return [string]$m.release_tag
        }
    } catch {
        Write-Host "  [warn] 读 jcef-api build_meta.json 失败: $($_.Exception.Message)" -ForegroundColor Yellow
    } finally {
        Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
    return ''
}

function Write-Manifest {
    param([string]$Dir)
    $files = Get-ChildItem -LiteralPath $Dir -Recurse -File
    $libcef = Join-Path $Dir 'libcef.dll'
    $sha = ''
    if (Test-Path -LiteralPath $libcef) { $sha = (Get-FileHash -LiteralPath $libcef -Algorithm SHA256).Hash }
    $m = Get-Content -LiteralPath (Join-Path $Dir 'build_meta.json') -Raw | ConvertFrom-Json
    $man = [ordered]@{
        capturedAt = (Get-Date).ToString('o')
        capturedFrom = $script:CopyFrom
        files = @($files).Count
        bytes = ($files | Measure-Object -Property Length -Sum).Sum
        sizes = [ordered]@{
            'libcef.dll' = (Get-Item -LiteralPath $libcef).Length
            'jcef.dll'   = (Get-Item -LiteralPath (Join-Path $Dir 'jcef.dll')).Length
        }
        libcefSha256 = $sha
        release_tag = [string]$m.release_tag
        platform = [string]$m.platform
        release_url = [string]$m.release_url
    }
    ($man | ConvertTo-Json -Depth 6) | Set-Content -LiteralPath (Join-Path $Dir 'MANIFEST.json') -Encoding utf8
    return $man
}

Write-Host "== fetch-cef ==" -ForegroundColor Cyan
Write-Host "  repo      : $script:RepoRoot"
Write-Host "  dest      : $DestDir"

# ── -Check 模式：只校验，不复制 ────────────────────────────────────────────────
if ($Check) {
    $target = if (Test-Path -LiteralPath $DestDir -PathType Container) { $DestDir } else { $SourceDir }
    $v = Test-CefBundle -Dir $target
    Write-Host "  检查目录  : $target"
    Write-Host "  文件/字节 : $($v.files) / $($v.bytes) ($([math]::Round($v.bytes/1MB,1)) MB)"
    Write-Host "  release_tag: $($v.releaseTag)"
    if ($v.ok) { Write-Host "  => OK" -ForegroundColor Green; exit 0 }
    Write-Host "  => FAIL" -ForegroundColor Red
    $v.problems | ForEach-Object { Write-Host "     - $_" -ForegroundColor Red }
    exit 1
}

# ── 来源 1：已有缓存目录 ───────────────────────────────────────────────────────
$srcValid = $null
if ($SourceDir -and (Test-Path -LiteralPath $SourceDir -PathType Container)) {
    $srcValid = Test-CefBundle -Dir $SourceDir
    Write-Host "  源目录    : $SourceDir"
    Write-Host "              $($srcValid.files) 文件 / $([math]::Round($srcValid.bytes/1MB,1)) MB / tag=$($srcValid.releaseTag)"
    if (-not $srcValid.ok) {
        Write-Host "  [warn] 源目录不完全合规：" -ForegroundColor Yellow
        $srcValid.problems | ForEach-Object { Write-Host "         - $_" -ForegroundColor Yellow }
    }
}

# ── 来源 2：jcef-natives jar ───────────────────────────────────────────────────
if (-not $srcValid -or -not $srcValid.ok) {
    if (-not $NativesJar -or -not (Test-Path -LiteralPath $NativesJar)) {
        Write-Host "  [fatal] 找不到可用的 CEF natives 源。" -ForegroundColor Red
        Write-Host "          用 -SourceDir 指一个完整缓存，或用 -NativesJar 指 jcef-natives-*.jar" -ForegroundColor Red
        exit 2
    }
    Write-Host "  从 natives jar 解包: $NativesJar"
    $tmp = Join-Path ([System.IO.Path]::GetTempPath()) ('jcefnat_' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $tmp -Force | Out-Null
    try {
        Copy-Item -LiteralPath $NativesJar -Destination (Join-Path $tmp 'natives.zip') -Force
        Expand-Archive -LiteralPath (Join-Path $tmp 'natives.zip') -DestinationPath (Join-Path $tmp 'x') -Force
        $targz = Get-ChildItem -LiteralPath (Join-Path $tmp 'x') -Recurse -File -Filter '*.tar.gz' | Select-Object -First 1
        if (-not $targz) { throw "natives jar 里没有 .tar.gz" }
        $gz = [System.IO.Compression.GZipStream]::new(
            [System.IO.File]::OpenRead($targz.FullName), [System.IO.Compression.CompressionMode]::Decompress)
        # 极简 tar 解包：只支持 ustar 普通文件（jcefbuild 的 tar 就是这种）
        $buf = New-Object byte[] 512
        $extract = Join-Path $tmp 'bundle'
        New-Item -ItemType Directory -Path $extract -Force | Out-Null
        $longName = ''
        while ($true) {
            $read = 0
            while ($read -lt 512) {
                $n = $gz.Read($buf, $read, 512 - $read)
                if ($n -le 0) { break }
                $read += $n
            }
            if ($read -lt 512) { break }
            if (($buf | Measure-Object -Sum).Sum -eq 0) { break }
            $name = ([System.Text.Encoding]::ASCII.GetString($buf, 0, 100)).Trim([char]0)
            $prefix = ([System.Text.Encoding]::ASCII.GetString($buf, 345, 155)).Trim([char]0)
            $sizeOct = ([System.Text.Encoding]::ASCII.GetString($buf, 124, 12)).Trim([char]0, ' ')
            $type = [System.Text.Encoding]::ASCII.GetString($buf, 156, 1)
            $size = 0; if ($sizeOct) { $size = [Convert]::ToInt64($sizeOct, 8) }
            if ($prefix) { $name = "$prefix/$name" }
            if ($type -eq 'L') {
                $lb = New-Object byte[] $size
                $off = 0
                while ($off -lt $size) { $off += $gz.Read($lb, $off, $size - $off) }
                $longName = ([System.Text.Encoding]::ASCII.GetString($lb)).Trim([char]0)
                $pad = (512 - ($size % 512)) % 512
                if ($pad) { $null = $gz.Read((New-Object byte[] $pad), 0, $pad) }
                continue
            }
            if ($longName) { $name = $longName; $longName = '' }
            $name = $name -replace '^\./', ''
            if ($name -and $type -ne '5') {
                $dest = Join-Path $extract $name
                $parent = Split-Path -Parent $dest
                if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
                if ($size -gt 0) {
                    $data = New-Object byte[] $size
                    $off = 0
                    while ($off -lt $size) { $off += $gz.Read($data, $off, $size - $off) }
                    [System.IO.File]::WriteAllBytes($dest, $data)
                } else {
                    [System.IO.File]::WriteAllBytes($dest, (New-Object byte[] 0))
                }
            } elseif ($name -and $type -eq '5') {
                $d = Join-Path $extract $name
                if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
            }
            $pad2 = (512 - ($size % 512)) % 512
            if ($pad2) { $null = $gz.Read((New-Object byte[] $pad2), 0, $pad2) }
        }
        $gz.Dispose()
        $SourceDir = $extract
        $script:CopyFrom = "natives-jar:$NativesJar"
        $srcValid = Test-CefBundle -Dir $extract
        if (-not $srcValid.ok) {
            Write-Host "  [fatal] 从 jar 解出的 bundle 校验失败：" -ForegroundColor Red
            $srcValid.problems | ForEach-Object { Write-Host "         - $_" -ForegroundColor Red }
            exit 3
        }
        Write-Host "  解出      : $($srcValid.files) 文件 / $([math]::Round($srcValid.bytes/1MB,1)) MB"
    } finally {
        # 解包目录要在复制完成后才能删，这里交给主流程
        $script:TempExtract = $tmp
    }
}

if (-not $script:CopyFrom) { $script:CopyFrom = "dir:$SourceDir" }

# ── 目标已就绪则跳过 ───────────────────────────────────────────────────────────
$destCheck = Test-CefBundle -Dir $DestDir
if ($destCheck.ok -and -not $Force) {
    Write-Host "  目标已存在且校验通过，跳过复制（-Force 可强制重来）" -ForegroundColor Green
    $tag = Get-ExpectedReleaseTag
    if ($tag -and $destCheck.releaseTag -ne $tag) {
        Write-Host "  [warn] release_tag 不匹配：cache=$($destCheck.releaseTag) classpath=$tag" -ForegroundColor Yellow
    } else { Write-Host "  release_tag 与 jcef-api 一致 ✔" -ForegroundColor Green }
    Write-Host "  文件/字节 : $($destCheck.files) / $([math]::Round($destCheck.bytes/1MB,1)) MB"
    exit 0
}

# ── 复制 ───────────────────────────────────────────────────────────────────────
Write-Host "  复制 -> $DestDir" -ForegroundColor Cyan
if (Test-Path -LiteralPath $DestDir) { Remove-Item -LiteralPath $DestDir -Recurse -Force }
New-Item -ItemType Directory -Path $DestDir -Force | Out-Null

$robolog = & robocopy $SourceDir $DestDir /MIR /NFL /NDL /NJH /NJS /NP /R:2 /W:2
$rc = $LASTEXITCODE
if ($rc -ge 8) { Write-Host "  [fatal] robocopy 失败 rc=$rc" -ForegroundColor Red; exit 4 }

# 空文件可能被某些拷贝工具丢掉，重建成必须存在的
$lock = Join-Path $DestDir 'install.lock'
if (-not (Test-Path -LiteralPath $lock)) { New-Item -ItemType File -Path $lock -Force | Out-Null }

$v = Test-CefBundle -Dir $DestDir
Write-Host "  结果      : $($v.files) 文件 / $([math]::Round($v.bytes/1MB,1)) MB"
Write-Host "  release_tag: $($v.releaseTag)"
if (-not $v.ok) {
    $v.problems | ForEach-Object { Write-Host "  [error] $_" -ForegroundColor Red }
    exit 5
}
$tag = Get-ExpectedReleaseTag
if ($tag) {
    if ($v.releaseTag -ne $tag) {
        Write-Host "  [warn] release_tag 不匹配：cache=$($v.releaseTag) classpath=$tag —— 运行时会触发重新安装（离线机将失败）" -ForegroundColor Yellow
    } else {
        Write-Host "  release_tag 与 classpath jcef-api 一致 ✔（离线免下载前提成立）" -ForegroundColor Green
    }
} else {
    Write-Host "  [warn] 本机 gradle 缓存里没有 jcef-api，跳过 release_tag 交叉校验" -ForegroundColor Yellow
}

$man = Write-Manifest -Dir $DestDir
Write-Host "  MANIFEST  : $([math]::Round($man.bytes/1MB,1)) MB, files=$($man.files), libcef.sha256=$($man.libcefSha256.Substring(0,16))..." -ForegroundColor Green

if ($script:TempExtract) { Remove-Item -LiteralPath $script:TempExtract -Recurse -Force -ErrorAction SilentlyContinue }
exit 0
