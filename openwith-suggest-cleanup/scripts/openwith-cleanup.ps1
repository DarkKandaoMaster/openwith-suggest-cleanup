<#
把某个软件从 Windows"打开方式"的"建议的应用"里去掉。
  -App <关键字>            匹配 ProgId / exe 名（正则，不分大小写），如 WorkBuddy
  默认（不加开关）          只读预览：列出所有登记、以及它是否被设成了默认程序
  -Apply                   先逐键导出 .reg 备份，再删除登记；有 HKLM 条目且非管理员时自动弹 UAC 提权
  -Undo -BackupDir <目录>   导回备份里的全部 .reg（有 HKLM 的会弹 UAC）
  -BackupRoot <目录>        备份放哪，默认 %USERPROFILE%\OpenWithBackup
兼容 Windows PowerShell 5.1；本文件带 UTF-8 BOM。
#>
param(
  [string]$App,
  [switch]$Apply,
  [switch]$Undo,
  [string]$BackupDir,
  [string]$BackupRoot = (Join-Path $env:USERPROFILE 'OpenWithBackup'),
  [string]$LogFile
)

$ErrorActionPreference = 'Stop'

function Test-Admin {
  ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Write-Out([string]$s) {
  Write-Output $s
  if ($LogFile) { $s | Out-File $LogFile -Append -Encoding utf8 }
}

function Invoke-Elevated([string]$argLine) {
  $log = Join-Path $env:TEMP ("openwith-cleanup-{0}.log" -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
  $full = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" $argLine -LogFile `"$log`""
  Write-Output "需要管理员权限，正在弹 UAC（请点「是」）..."
  Start-Process powershell -Verb RunAs -Wait -ArgumentList $full
  if (Test-Path $log) { Get-Content $log -Encoding UTF8 } else { Write-Output "没有拿到提权进程的日志：UAC 可能被拒绝。" }
}

# 收集所有登记。每条：Hive, Ext, Kind, Name, RegKey(reg.exe 写法), PsKey
function Get-Entries([string]$pattern) {
  $list = New-Object System.Collections.ArrayList
  $hives = @(
    @{ tag = 'HKCU'; ps = 'HKCU:\Software\Classes'; reg = 'HKCU\Software\Classes' },
    @{ tag = 'HKLM'; ps = 'HKLM:\Software\Classes'; reg = 'HKLM\Software\Classes' }
  )
  foreach ($h in $hives) {
    foreach ($extKey in (Get-ChildItem $h.ps -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -like '.*' })) {
      $ext = $extKey.PSChildName
      # .ext\OpenWithProgids：值名就是 ProgId（"建议的应用"主要来自这里）
      $k = Join-Path $extKey.PSPath 'OpenWithProgids'
      if (Test-Path $k) {
        foreach ($n in ((Get-Item $k).GetValueNames() | Where-Object { $_ -match $pattern })) {
          [void]$list.Add([pscustomobject]@{ Hive = $h.tag; Ext = $ext; Kind = 'OpenWithProgids'; Name = $n; RegKey = "$($h.reg)\$ext\OpenWithProgids"; PsKey = $k; IsSubKey = $false })
        }
      }
      # .ext\OpenWithList：子键名是 exe
      $k = Join-Path $extKey.PSPath 'OpenWithList'
      if (Test-Path $k) {
        foreach ($sk in (Get-ChildItem $k -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -match $pattern })) {
          [void]$list.Add([pscustomobject]@{ Hive = $h.tag; Ext = $ext; Kind = 'OpenWithList'; Name = $sk.PSChildName; RegKey = "$($h.reg)\$ext\OpenWithList"; PsKey = $k; IsSubKey = $true })
        }
      }
    }
  }
  # 资源管理器自己记的：FileExts\.ext\OpenWithProgids（值名是 ProgId）
  $fe = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts'
  foreach ($extKey in (Get-ChildItem $fe -ErrorAction SilentlyContinue)) {
    $k = Join-Path $extKey.PSPath 'OpenWithProgids'
    if (Test-Path $k) {
      foreach ($n in ((Get-Item $k).GetValueNames() | Where-Object { $_ -match $pattern })) {
        [void]$list.Add([pscustomobject]@{ Hive = 'HKCU'; Ext = $extKey.PSChildName; Kind = 'FileExts\OpenWithProgids'; Name = $n; RegKey = "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts\$($extKey.PSChildName)\OpenWithProgids"; PsKey = $k; IsSubKey = $false })
      }
    }
  }
  return $list
}

function Get-Defaults([string]$pattern) {
  $fe = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts'
  foreach ($extKey in (Get-ChildItem $fe -ErrorAction SilentlyContinue)) {
    $uc = Join-Path $extKey.PSPath 'UserChoice'
    if (Test-Path $uc) {
      $p = (Get-ItemProperty $uc -ErrorAction SilentlyContinue).ProgId
      if ($p -match $pattern) { "$($extKey.PSChildName) -> $p" }
    }
  }
}

# ---------------- 撤销 ----------------
if ($Undo) {
  if (-not $BackupDir -or -not (Test-Path $BackupDir)) { throw "撤销要给 -BackupDir（备份目录）" }
  $files = Get-ChildItem $BackupDir -Filter *.reg
  $needAdmin = [bool]($files | Where-Object { $_.Name -like 'HKLM_*' })
  if ($needAdmin -and -not (Test-Admin)) { Invoke-Elevated "-Undo -BackupDir `"$BackupDir`""; return }
  $ok = 0
  foreach ($f in $files) {
    & cmd.exe /c "reg import `"$($f.FullName)`" >nul 2>nul"
    if ($LASTEXITCODE -eq 0) { $ok++ } else { Write-Out "导入失败：$($f.Name)" }
  }
  Write-Out "已导回 $ok / $($files.Count) 个 .reg。"
  return
}

if (-not $App) { throw "要给 -App <关键字>，例如 -App WorkBuddy" }
$pattern = $App

$entries = Get-Entries $pattern
$defaults = @(Get-Defaults $pattern)

# ---------------- 预览 ----------------
if (-not $Apply) {
  Write-Out "匹配 '$App' 的打开方式登记：$($entries.Count) 条"
  $entries | Sort-Object Hive, Kind, Ext | ForEach-Object { Write-Out ("  {0}  {1,-26} {2,-8} {3}" -f $_.Hive, $_.Kind, $_.Ext, $_.Name) }
  if ($defaults.Count) {
    Write-Out "注意：以下扩展名的默认程序就是它（本脚本不改默认程序，要用户在 设置→默认应用 自己改）："
    $defaults | ForEach-Object { Write-Out "  $_" }
  } else { Write-Out "没有扩展名把它设成默认程序。" }
  if ($entries | Where-Object Hive -eq 'HKLM') { Write-Out "含 HKLM 条目，-Apply 时会弹 UAC。" }
  return
}

# ---------------- 执行 ----------------
if ($entries.Count -eq 0) { Write-Out "没有匹配 '$App' 的登记，不用处理。"; return }
if (($entries | Where-Object Hive -eq 'HKLM') -and -not (Test-Admin)) {
  Invoke-Elevated "-App `"$App`" -Apply -BackupRoot `"$BackupRoot`""
  return
}

$safeName = ($App -replace '[\\/:*?"<>|]', '_')
$dir = Join-Path $BackupRoot ("{0}打开方式注册表备份_{1}" -f $safeName, (Get-Date -Format 'yyyy-MM-dd_HHmmss'))
New-Item -ItemType Directory -Force $dir | Out-Null

# 每个键导出一次
$i = 0
foreach ($rk in ($entries | Select-Object -ExpandProperty RegKey -Unique)) {
  $i++
  $tag = $rk.Split('\')[0]
  $f = Join-Path $dir ("{0}_{1:D3}.reg" -f $tag, $i)
  & reg.exe export $rk $f /y | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "备份失败，已停止，未做任何删除：$rk" }
}

$removed = 0; $failed = 0
foreach ($e in $entries) {
  try {
    if ($e.IsSubKey) { Remove-Item -Path (Join-Path $e.PsKey $e.Name) -Recurse -ErrorAction Stop }
    else { Remove-ItemProperty -Path $e.PsKey -Name $e.Name -ErrorAction Stop }
    $removed++
  } catch { $failed++; Write-Out "失败：$($e.Hive) $($e.Ext) $($e.Kind) $($e.Name)：$($_.Exception.Message)" }
}
$left = (Get-Entries $pattern).Count
Write-Out "已删除 $removed 条，失败 $failed 条，复查剩余 $left 条。"
Write-Out "备份目录：$dir"
Write-Out "撤销：-Undo -BackupDir `"$dir`""
