<#
.SYNOPSIS
  Mutual-exclusion lock for GUI experiments on the original SuperMemo.

.DESCRIPTION
  Problem: several agents launch sm19.exe at the same time and call
  SetForegroundWindow + SendKeys. They steal focus from each other and
  every experiment fails.

  Solution: acquire this lock before any GUI experiment, release after.
  If the lock is held, wait. Stale locks (held longer than -StaleMinutes)
  are taken over automatically.

  NOTE: this file is intentionally pure ASCII. PowerShell 5.1 reads
  BOM-less UTF-8 as CP936 and mangles non-ASCII text.

.EXAMPLE
  .\gui_lock.ps1 -Action acquire -Owner agent-2 -Purpose "template probe"
  try {
      # ... launch sm19.exe, run experiment, screenshot ...
  } finally {
      .\gui_lock.ps1 -Action release -Owner agent-2
  }

.EXAMPLE
  .\gui_lock.ps1 -Action hold -Owner agent-3 -Purpose "FI probe" -Script {
      Start-Process C:\sm19probe\app\sm19.exe 'C:\sm19probe\B1'
      Start-Sleep 8
  }
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)]
    [ValidateSet('acquire','release','status','hold')]
    [string]$Action,

    [string]$Owner = "unknown",
    [string]$Purpose = "",
    [int]$TimeoutSec = 900,
    [int]$StaleMinutes = 15,
    [scriptblock]$Script = $null
)

$ErrorActionPreference = 'Stop'
$LockDir  = 'C:\sm19work'
$LockFile = Join-Path $LockDir 'gui.lock'

if (-not (Test-Path $LockDir)) { New-Item -ItemType Directory -Path $LockDir -Force | Out-Null }

function Get-LockInfo {
    if (-not (Test-Path $LockFile)) { return $null }
    try { return Get-Content $LockFile -Raw -Encoding UTF8 | ConvertFrom-Json } catch { return $null }
}

function Write-LockInfo([string]$own, [string]$why) {
    $info = [ordered]@{
        owner       = $own
        purpose     = $why
        pid         = $PID
        host        = $env:COMPUTERNAME
        acquired    = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
        acquiredUtc = (Get-Date).ToUniversalTime().ToString('o')
    }
    $info | ConvertTo-Json | Set-Content $LockFile -Encoding UTF8
}

function Test-Stale($info) {
    if (-not $info -or -not $info.acquiredUtc) { return $true }
    try {
        $t = [datetime]::Parse($info.acquiredUtc).ToUniversalTime()
        return ((Get-Date).ToUniversalTime() - $t).TotalMinutes -gt $StaleMinutes
    } catch { return $true }
}

function Do-Acquire {
    $deadline = (Get-Date).AddSeconds($TimeoutSec)
    $waited = 0
    while ((Get-Date) -lt $deadline) {
        if (Test-Path $LockFile) {
            $info = Get-LockInfo
            if (Test-Stale $info) {
                Write-Host "[gui_lock] taking over stale lock (was $($info.owner) / $($info.acquired))" -ForegroundColor Yellow
                Remove-Item $LockFile -Force -ErrorAction SilentlyContinue
            } else {
                if ($waited % 10 -eq 0) {
                    Write-Host "[gui_lock] waiting... holder=$($info.owner) purpose=$($info.purpose) since $($info.acquired)" -ForegroundColor DarkGray
                }
                Start-Sleep -Seconds 1
                $waited++
                continue
            }
        }
        try {
            $fs = [System.IO.File]::Open($LockFile, [System.IO.FileMode]::CreateNew,
                                          [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
            $fs.Close()
        } catch {
            Start-Sleep -Seconds 1
            $waited++
            continue
        }
        Write-LockInfo $Owner $Purpose
        Write-Host "[gui_lock] ACQUIRED owner=$Owner purpose=$Purpose" -ForegroundColor Green
        return $true
    }
    Write-Host "[gui_lock] TIMEOUT after ${TimeoutSec}s" -ForegroundColor Red
    return $false
}

function Do-Release {
    if (-not (Test-Path $LockFile)) {
        Write-Host "[gui_lock] no lock file, nothing to release" -ForegroundColor DarkGray
        return
    }
    $info = Get-LockInfo
    if ($info -and $info.owner -ne $Owner) {
        Write-Host "[gui_lock] lock is held by $($info.owner), not $Owner -- not releasing" -ForegroundColor Yellow
        return
    }
    Remove-Item $LockFile -Force -ErrorAction SilentlyContinue
    Write-Host "[gui_lock] RELEASED owner=$Owner" -ForegroundColor Green
}

switch ($Action) {
    'status' {
        if (Test-Path $LockFile) {
            $info = Get-LockInfo
            Write-Host "LOCK HELD:" -ForegroundColor Yellow
            $info | Format-List
            if (Test-Stale $info) { Write-Host "  -> stale, can be taken over" -ForegroundColor Red }
        } else {
            Write-Host "LOCK FREE" -ForegroundColor Green
        }
        Write-Host ""
        Write-Host "running sm19 processes:"
        Get-Process -Name 'sm19' -ErrorAction SilentlyContinue | ForEach-Object {
            $p = try { $_.Path } catch { '?' }
            Write-Host ("  PID {0,-6} {1}" -f $_.Id, $p)
        }
    }
    'acquire' {
        if (Do-Acquire) { exit 0 } else { exit 1 }
    }
    'release' {
        Do-Release
    }
    'hold' {
        if (-not $Script) { Write-Host "hold requires -Script" -ForegroundColor Red; exit 2 }
        if (-not (Do-Acquire)) { exit 1 }
        try {
            & $Script
        } finally {
            Do-Release
        }
    }
}
