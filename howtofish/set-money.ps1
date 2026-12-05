# How to Fish v1.1.3 —— 金钱写入脚本
# 用法: pwsh -NoProfile -File set-money.ps1 -Money 99999
# 说明: 存档是明文 JSON(Unity JsonUtility 生成)，用字符串替换改 "Money":N，
#       能保持字段顺序与浮点格式不变，避免 JsonUtility 重新序列化时出意外。
param(
    [int]$Money = 99999,
    [string]$SaveDir = (Join-Path $env:USERPROFILE 'AppData\LocalLow\Dazed Games\How to Fish\Saves\76561197960287777'),
    [string]$WorkDir = 'F:\Projects\逆向\howtofish'
)

$ErrorActionPreference = 'Stop'
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Get-FileStamp { (Get-Item -LiteralPath $args[0]).LastWriteTime.ToString('yyyyMMdd-HHmmss') }

$targets = @(
    (Join-Path $SaveDir 'Sfgd.txt'),
    (Join-Path $SaveDir 'Sfgd.txt.backup')
) | Where-Object { Test-Path -LiteralPath $_ }

if (-not $targets) { throw "没有找到存档文件: $SaveDir" }

# 0) 备份区
$stamp = (Get-Date).ToString('yyyyMMdd-HHmmss')
$bakDir = Join-Path $WorkDir "backup-$stamp"
New-Item -ItemType Directory -Force -Path $bakDir | Out-Null

$changed = @()
foreach ($f in $targets) {
    $text = [System.IO.File]::ReadAllText($f, [System.Text.Encoding]::UTF8)
    Copy-Item -LiteralPath $f -Destination (Join-Path $bakDir (Split-Path $f -Leaf)) -Force

    $m = [regex]::Match($text, '"Money":(-?\d+)')
    if (-not $m.Success) { throw "$f 里找不到 Money 字段" }
    $old = [int]$m.Groups[1].Value

    if ($old -eq $Money) {
        Write-Output ("= {0} 已经是 {1}，跳过" -f (Split-Path $f -Leaf), $Money)
        continue
    }
    # 只替换第一处 Money 字段(存档顶层的那个)
    $newText = [regex]::Replace($text, '"Money":-?\d+', ('"Money":' + $Money), 1)

    # 先校验替换后的 JSON 仍然可解析，再落地
    try { $obj = $newText | ConvertFrom-Json } catch { throw "$f 替换后 JSON 解析失败: $_" }
    if ($obj.Money -ne $Money) { throw "$f 替换后 Money 校验不符: $($obj.Money)" }

    [System.IO.File]::WriteAllText($f, $newText, $utf8NoBom)
    $changed += "  {0}: Money {1} -> {2}" -f (Split-Path $f -Leaf), $old, $Money
}

Write-Output '--- 结果 ---'
Get-ChildItem -LiteralPath $SaveDir | Select-Object @{n='时间';e={$_.LastWriteTime.ToString('HH:mm:ss')}},Length,Name | Format-Table -AutoSize
foreach ($f in $targets) {
    $t = [System.IO.File]::ReadAllText($f, [System.Text.Encoding]::UTF8)
    $mm = [regex]::Match($t, '"Money":(-?\d+)').Groups[1].Value
    Write-Output ("校验 {0}: Money={1}" -f (Split-Path $f -Leaf), $mm)
}
Write-Output ("备份在: {0}" -f $bakDir)
if ($changed) { Write-Output '已修改:'; $changed | ForEach-Object { Write-Output $_ } }
