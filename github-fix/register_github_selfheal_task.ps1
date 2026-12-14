param(
  [string]$TaskName = 'GitHubHostsSelfHeal',
  [int]$IntervalMinutes = 30,
  [string]$WorkDir = (Join-Path $env:LOCALAPPDATA 'github-hosts-selfheal')
)

# 注册 GitHub hosts 自愈计划任务（需管理员权限运行本脚本）
# 行为：登录时 + 每 N 分钟运行一次 github_hosts_selfheal.ps1
$ErrorActionPreference = 'Stop'
$script = Join-Path $PSScriptRoot 'github_hosts_selfheal.ps1'
if (-not (Test-Path -LiteralPath $script)) { throw "找不到 $script" }

$ps = 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe'
if (-not (Test-Path $ps)) { $ps = 'powershell.exe' }

Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue

$action    = New-ScheduledTaskAction -Execute $ps -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$script`" -WorkDir `"$WorkDir`""
$logon     = New-ScheduledTaskTrigger -AtLogOn
$every     = New-ScheduledTaskTrigger -Once -At ((Get-Date).AddMinutes(1)) -RepetitionInterval (New-TimeSpan -Minutes $IntervalMinutes) -RepetitionDuration (New-TimeSpan -Days 3650)
$set       = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Minutes 15)
$principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType S4U -RunLevel Highest

Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger @($logon,$every) -Settings $set -Principal $principal -Force | Out-Null
Write-Host "已注册计划任务：$TaskName（每 $IntervalMinutes 分钟 + 登录时）"

Start-ScheduledTask -TaskName $TaskName
Start-Sleep -Seconds 25
Get-ScheduledTaskInfo -TaskName $TaskName | Select-Object LastRunTime,LastTaskResult,NextRunTime | Format-List
$logFile = Join-Path $WorkDir 'github_hosts_auto.log'
if (Test-Path -LiteralPath $logFile) { Get-Content -LiteralPath $logFile -Tail 4 }