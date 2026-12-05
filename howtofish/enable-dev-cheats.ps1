# 轮询等待游戏释放 Assembly-CSharp.dll，然后打开发者作弊补丁
# 说明: dll 被游戏映射时无法以写方式打开，所以不断重试 ilpatch（它返回 7 表示暂时锁住）
param(
    [string]$Dll      = 'F:\Games\How.to.Fish.v1.1.3\How to Fish_Data\Managed\Assembly-CSharp.dll',
    [string]$PatchExe = 'F:\Projects\逆向\howtofish\ilpatch\bin\Release\net8.0\ilpatch.exe',
    [string]$Backup   = 'F:\Projects\逆向\howtofish\Assembly-CSharp.orig.dll',
    [int]$MaxMinutes  = 240
)
$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $Backup)) {
    Copy-Item -LiteralPath $Dll -Destination $Backup -Force
    Write-Output ("已备份原始 dll -> {0}" -f $Backup)
}
Write-Output ("当前 dll SHA256 = {0}" -f (Get-FileHash -LiteralPath $Dll -Algorithm SHA256).Hash)
Write-Output ("备份 dll SHA256 = {0}" -f (Get-FileHash -LiteralPath $Backup -Algorithm SHA256).Hash)

$deadline = (Get-Date).AddMinutes($MaxMinutes)
$attempt  = 0
while ((Get-Date) -lt $deadline) {
    $attempt++
    & $PatchExe $Dll --apply
    $code = $LASTEXITCODE
    if ($code -eq 0) {
        Write-Output ("{0:HH:mm:ss} 第 {1} 次尝试: 补丁完成" -f (Get-Date), $attempt)
        break
    }
    elseif ($code -eq 7) {
        Start-Sleep -Seconds 10
        continue
    }
    else {
        Write-Output ("{0:HH:mm:ss} 第 {1} 次尝试: 失败 exit={2}" -f (Get-Date), $attempt, $code)
        exit $code
    }
}
if ((Get-Date) -ge $deadline) { Write-Output 'TIMEOUT: 一直没等到游戏退出，未修改'; exit 1 }

# 复核
& $PatchExe $Dll
Write-Output ("补丁后 SHA256 = {0}" -f (Get-FileHash -LiteralPath $Dll -Algorithm SHA256).Hash)
$b = [System.IO.File]::ReadAllBytes($Dll)
Write-Output ("偏移 0x1F411 字节 = {0}" -f (($b[0x1F411..0x1F416] | ForEach-Object { $_.ToString('x2') }) -join ' '))
Write-Output ("dll 修改时间 = {0}" -f (Get-Item -LiteralPath $Dll).LastWriteTime)
