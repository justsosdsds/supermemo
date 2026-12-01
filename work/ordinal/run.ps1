param(
  [Parameter(Mandatory=$true)][string]$Name,
  [Parameter(Mandatory=$true)][string]$Actions,
  [string]$Src = 'C:\supermemo\systems\EXTEST',
  [string]$Patch = '',
  [switch]$Reset
)
# Convenience wrapper: acquire the GUI lock, run one isolated-copy experiment,
# release the lock.  All output lands in <script dir>\logs\<Name>.*
# ASCII only: the root is derived from $PSScriptRoot so no non-ASCII literal
# ever appears in this file.
$ErrorActionPreference = 'Stop'
$Root = $PSScriptRoot
$Logs = Join-Path $Root 'logs'
if (-not (Test-Path $Logs)) { New-Item -ItemType Directory -Path $Logs -Force | Out-Null }
$coll = 'C:\sm19probe\' + $Name
$prefix = Join-Path $Logs $Name
$py = Join-Path $Root 'ord.py'
$mk = Join-Path $Root 'mk_copy.py'
$sess = Join-Path $Root 'session.ps1'
$lock = Join-Path $Root '..\..\sm19src\tools\gui_lock.ps1'
$lock = [System.IO.Path]::GetFullPath($lock)

& $lock -Action acquire -Owner agent-27 -Purpose "ordinal $Name" | Out-Null
if (-not (Test-Path 'C:\sm19work\gui.lock')) { throw 'lock not acquired' }
try {
  if ($Reset -or -not (Test-Path -LiteralPath (Join-Path $coll 'info\ElementInfo.dat'))) {
    & python $mk $Src $coll --reset
  }
  if ($Patch) {
    $pairs = @($Patch -split ',')
    Write-Host '===== patching ordinals ====='
    & python $py patch $coll @pairs
  }
  & python $py md5 $coll ($prefix + '.before.json') | Out-Null
  & python $py dump $coll ($prefix + '.before.txt') | Out-Null
  & $sess -Collection $coll -OutPrefix $prefix -Actions $Actions
  & python $py md5 $coll ($prefix + '.after.json') | Out-Null
  & python $py dump $coll ($prefix + '.after.txt') | Out-Null
  Write-Host ''
  Write-Host '===== changed files ====='
  & python $py diff ($prefix + '.before.json') ($prefix + '.after.json')
  Write-Host ''
  Write-Host '===== ordinal dump diff ====='
  $b = Get-Content ($prefix + '.before.txt') -Encoding utf8
  $a = Get-Content ($prefix + '.after.txt') -Encoding utf8
  Compare-Object $b $a | ForEach-Object { "$($_.SideIndicator) $($_.InputObject)" }
}
finally {
  & $lock -Action release -Owner agent-27 | Out-Null
}
