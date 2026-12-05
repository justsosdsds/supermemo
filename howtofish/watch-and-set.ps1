# 等游戏彻底退出(存档静默 2 分钟)后，把金钱改成 99999
# 逻辑: 每 15s 看一次 Sfgd.txt 的修改时间；连续 120s 没动静 → 再等 20s 复核 → 没动才改
param(
    [int]$Money = 99999,
    [int]$IdleSeconds = 120,
    [int]$MaxMinutes = 25,
    [string]$SaveDir = (Join-Path $env:USERPROFILE 'AppData\LocalLow\Dazed Games\How to Fish\Saves\76561197960287777')
)
$ErrorActionPreference = 'Stop'
$file = Join-Path $SaveDir 'Sfgd.txt'
if (-not (Test-Path -LiteralPath $file)) { throw "存档不存在: $file" }

$deadline = (Get-Date).AddMinutes($MaxMinutes)
$last = (Get-Item -LiteralPath $file).LastWriteTime
Write-Output ("开始监听 {0} ，当前最后写入 {1:HH:mm:ss}" -f $file, $last)

while ((Get-Date) -lt $deadline) {
    Start-Sleep -Seconds 15
    $cur = (Get-Item -LiteralPath $file).LastWriteTime
    if ($cur -ne $last) {
        $last = $cur
        Write-Output ("仍在存档: {0:HH:mm:ss}" -f $cur)
        continue
    }
    if (((Get-Date) - $cur).TotalSeconds -ge $IdleSeconds) { break }
}

if ((Get-Date) -ge $deadline) { throw "超时：$MaxMinutes 分钟内存档一直在写，游戏没关，未修改" }

Start-Sleep -Seconds 20
$cur2 = (Get-Item -LiteralPath $file).LastWriteTime
if (((Get-Date) - $cur2).TotalSeconds -lt $IdleSeconds) {
    throw ("存档又更新了({0:HH:mm:ss})，游戏应该还在跑，未修改" -f $cur2)
}

Write-Output ("存档已静止 {0:N0}s，开始修改..." -f ((Get-Date) - $cur2).TotalSeconds)
& (Join-Path $PSScriptRoot 'set-money.ps1') -Money $Money -SaveDir $SaveDir -WorkDir $PSScriptRoot
