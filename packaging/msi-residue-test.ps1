<#
.SYNOPSIS
  MSI 安装/卸载残留检查（per-user 安装，不需要管理员）。

.DESCRIPTION
  依次做：
    1. 记录安装前状态（安装目录 / 开始菜单快捷方式 / 卸载注册表项）
    2. msiexec /i <msi> /qn /l*v
    3. 记录安装后状态（含安装目录里有没有自带 cef）
    4. msiexec /x <ProductCode> /qn /l*v
    5. 记录卸载后残留（目录、快捷方式、注册表项、LOCALAPPDATA 里的 CEF 缓存）

  注意：本脚本**不启动**应用（避免首次运行去下 310 MB CEF）。
  如果要验证「装完就能离线跑」，见 verify-clean-env.ps1。

.PARAMETER KeepInstalled
  装完不卸载（想手工点快捷方式看效果时用）
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$MsiPath,
    [string]$ProductName = 'SuperMemoKotlin',
    [string]$LogDir,
    [switch]$KeepInstalled
)

$ErrorActionPreference = 'Stop'
$script:RepoRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
if (-not $LogDir) { $LogDir = Join-Path $script:RepoRoot 'dist\clean-env' }
New-Item -ItemType Directory -Path $LogDir -Force | Out-Null

function Get-UninstallEntries {
    $roots = @(
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )
    $out = @()
    foreach ($r in $roots) {
        $out += Get-ItemProperty $r -ErrorAction SilentlyContinue |
            Where-Object { $_.DisplayName -and $_.DisplayName -like "*$ProductName*" } |
            Select-Object DisplayName, DisplayVersion, InstallLocation, PSChildName,
                @{n = 'hive'; e = { if ($_.PSPath -like '*HKEY_CURRENT_USER*') { 'HKCU' } else { 'HKLM' } } }
    }
    return $out
}

function Get-Shortcuts {
    $dirs = @(
        (Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'),
        (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs'),
        ([Environment]::GetFolderPath('Desktop'))
    )
    $out = @()
    foreach ($d in $dirs) {
        if (Test-Path -LiteralPath $d) {
            $out += Get-ChildItem -LiteralPath $d -Recurse -Filter '*.lnk' -ErrorAction SilentlyContinue |
                Where-Object { $_.Name -like "*$ProductName*" -or $_.FullName -like '*SuperMemo*' } |
                Select-Object FullName
        }
    }
    return $out
}

function Get-InstallDirs {
    $cands = @(
        (Join-Path $env:LOCALAPPDATA "Programs\$ProductName"),
        (Join-Path $env:LOCALAPPDATA $ProductName),
        (Join-Path $env:ProgramFiles $ProductName),
        (Join-Path ${env:ProgramFiles(x86)} $ProductName)
    )
    $out = @()
    foreach ($c in $cands) {
        if ($c -and (Test-Path -LiteralPath $c)) {
            $f = Get-ChildItem -LiteralPath $c -Recurse -File -ErrorAction SilentlyContinue
            $out += [pscustomobject]@{
                path = $c; files = @($f).Count
                mb = [math]::Round((($f | Measure-Object -Property Length -Sum).Sum) / 1MB, 1)
                hasCef = (Test-Path -LiteralPath (Join-Path $c 'cef\libcef.dll'))
                hasRuntime = (Test-Path -LiteralPath (Join-Path $c 'runtime\bin\jvm.dll'))
                hasExe = (Test-Path -LiteralPath (Join-Path $c "$ProductName.exe"))
            }
        }
    }
    return $out
}

function Get-Snapshot {
    [ordered]@{
        installDirs = @(Get-InstallDirs)
        uninstallEntries = @(Get-UninstallEntries)
        shortcuts = @(Get-Shortcuts)
        localAppDataCef = Test-Path -LiteralPath (Join-Path $env:LOCALAPPDATA "$ProductName\cef")
    }
}

if (-not (Test-Path -LiteralPath $MsiPath)) { throw "MSI 不存在: $MsiPath" }
$msi = Get-Item -LiteralPath $MsiPath
$ev = [ordered]@{
    startedAt = (Get-Date).ToString('o')
    msi = $msi.FullName
    msiMB = [math]::Round($msi.Length / 1MB, 1)
    before = $null; install = $null; afterInstall = $null
    uninstall = $null; afterUninstall = $null
    leftovers = [ordered]@{}
}

Write-Host "== msi-residue-test ==" -ForegroundColor Cyan
Write-Host ("  msi: {0} ({1} MB)" -f $msi.FullName, $ev.msiMB)

# 先确认没装过（装过就先卸，避免状态污染）
$pre = Get-UninstallEntries
if ($pre) {
    Write-Host "  发现已安装实例，先卸载..." -ForegroundColor Yellow
    foreach ($e in $pre) {
        & msiexec.exe /x $e.PSChildName /qn /norestart | Out-Null
        Start-Sleep -Seconds 3
    }
}

$ev.before = Get-Snapshot
Write-Host ("  装前: 安装目录 {0} / 卸载项 {1} / 快捷方式 {2}" -f `
    @($ev.before.installDirs).Count, @($ev.before.uninstallEntries).Count, @($ev.before.shortcuts).Count)

# ── 安装 ──────────────────────────────────────────────────────────────────────
$log1 = Join-Path $LogDir 'msi-install.log'
Write-Host "  安装中 (msiexec /i /qn) ..." -ForegroundColor Cyan
$p = Start-Process -FilePath "$env:SystemRoot\System32\msiexec.exe" `
    -ArgumentList @('/i', "`"$($msi.FullName)`"", '/qn', '/norestart', '/l*v', "`"$log1`"") `
    -Wait -PassThru
$ev.install = [ordered]@{ exitCode = $p.ExitCode; log = $log1 }
Write-Host ("  安装 exit={0}" -f $p.ExitCode)
if ($p.ExitCode -ne 0 -and $p.ExitCode -ne 3010) { Write-Host "  [error] 安装失败，见 $log1" -ForegroundColor Red }
Start-Sleep -Seconds 2
$ev.afterInstall = Get-Snapshot
foreach ($d in @($ev.afterInstall.installDirs)) {
    Write-Host ("  装后目录: {0}  {1} 文件 / {2} MB  exe={3} runtime={4} cef={5}" -f `
        $d.path, $d.files, $d.mb, $d.hasExe, $d.hasRuntime, $d.hasCef)
}
foreach ($e in @($ev.afterInstall.uninstallEntries)) {
    Write-Host ("  卸载项  : {0} {1} -> {2} [{3}\{4}]" -f $e.DisplayName, $e.DisplayVersion, $e.InstallLocation, $e.hive, $e.PSChildName)
}
@($ev.afterInstall.shortcuts) | ForEach-Object { Write-Host ("  快捷方式: {0}" -f $_.FullName) }

if ($KeepInstalled) {
    Write-Host "  -KeepInstalled：不卸载，退出" -ForegroundColor Yellow
    $ev | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $LogDir 'msi-residue.json') -Encoding utf8
    exit 0
}

# ── 卸载 ──────────────────────────────────────────────────────────────────────
$codes = @($ev.afterInstall.uninstallEntries | ForEach-Object { $_.PSChildName } | Select-Object -Unique)
if (-not $codes) { Write-Host "  [warn] 找不到 ProductCode，跳过卸载" -ForegroundColor Yellow }
$log2 = Join-Path $LogDir 'msi-uninstall.log'
foreach ($c in $codes) {
    Write-Host "  卸载中 ($c) ..." -ForegroundColor Cyan
    $p2 = Start-Process -FilePath "$env:SystemRoot\System32\msiexec.exe" `
        -ArgumentList @('/x', $c, '/qn', '/norestart', '/l*v', "`"$log2`"") -Wait -PassThru
    $ev.uninstall = [ordered]@{ productCode = $c; exitCode = $p2.ExitCode; log = $log2 }
    Write-Host ("  卸载 exit={0}" -f $p2.ExitCode)
    Start-Sleep -Seconds 3
}
$ev.afterUninstall = Get-Snapshot
Write-Host ("  卸后: 安装目录 {0} / 卸载项 {1} / 快捷方式 {2} / LOCALAPPDATA cef {3}" -f `
    @($ev.afterUninstall.installDirs).Count, @($ev.afterUninstall.uninstallEntries).Count,
    @($ev.afterUninstall.shortcuts).Count, $ev.afterUninstall.localAppDataCef)

# ── 残留 ──────────────────────────────────────────────────────────────────────
$ev.leftovers['installDirs'] = @($ev.afterUninstall.installDirs | ForEach-Object { $_.path })
$ev.leftovers['uninstallEntries'] = @($ev.afterUninstall.uninstallEntries | ForEach-Object { $_.PSChildName })
$ev.leftovers['shortcuts'] = @($ev.afterUninstall.shortcuts | ForEach-Object { $_.FullName })
$ev.leftovers['installDirContent'] = @()
foreach ($d in @($ev.afterUninstall.installDirs)) {
    $ev.leftovers['installDirContent'] += @(Get-ChildItem -LiteralPath $d.path -Force -ErrorAction SilentlyContinue |
        Select-Object -First 20 | ForEach-Object { $_.FullName })
}
$ev.finishedAt = (Get-Date).ToString('o')
$ev | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $LogDir 'msi-residue.json') -Encoding utf8

$residual = ($ev.leftovers['installDirs'].Count + $ev.leftovers['uninstallEntries'].Count + $ev.leftovers['shortcuts'].Count)
if ($residual -eq 0) {
    Write-Host "  卸载干净：无残留 ✔" -ForegroundColor Green
} else {
    Write-Host ("  [warn] 有 {0} 项残留，见 {1}" -f $residual, (Join-Path $LogDir 'msi-residue.json')) -ForegroundColor Yellow
}
Write-Host ("  证据: {0}" -f (Join-Path $LogDir 'msi-residue.json'))
