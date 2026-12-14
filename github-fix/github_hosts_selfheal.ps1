param(
  [int]$MaxTry = 5,
  [string]$WorkDir = (Join-Path $env:LOCALAPPDATA 'github-hosts-selfheal')
)

# GitHub 主机解析自愈脚本 v3 —— 兼容 Windows PowerShell 5.1 与 PowerShell 7
# 逻辑：当前 IP 存活则不动 -> 否则顺序探测候选池 -> 逐个"写入后连续两次校验"定型 -> 日志
# 需管理员权限（要写 hosts）
$ErrorActionPreference = 'Stop'
$hosts = 'C:\Windows\System32\drivers\etc\hosts'
if (-not (Test-Path -LiteralPath $WorkDir)) { New-Item -ItemType Directory -Force -Path $WorkDir | Out-Null }
$log   = Join-Path $WorkDir 'github_hosts_auto.log'
$bkDir = $WorkDir

function L($m){
  $line = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $m"
  Add-Content -LiteralPath $log -Value $line -Encoding UTF8
  Write-Host $line
}

# 按历史命中率排序，越可能可用越靠前（顺序探测可提早结束）
$pool = @(
  '20.27.177.113','20.205.243.166','20.6.7.17','4.228.31.150',
  '20.26.156.215','20.200.245.247','20.201.28.151','20.207.73.82',
  '20.248.137.48','20.175.192.147','20.233.83.145','20.29.134.23',
  '20.49.166.181','20.87.245.0','4.208.26.197','4.237.22.38',
  '140.82.112.3','140.82.112.4','140.82.113.3','140.82.113.4',
  '140.82.114.3','140.82.114.4','140.82.116.3','140.82.116.4'
)

function Write-HostsIP($ip){
  $lines = Get-Content -LiteralPath $hosts
  $kept  = $lines | Where-Object { $_ -notmatch 'github\.com' -and $_ -notmatch 'GITHUB-FIX' }
  $all   = @($kept) + @('# GITHUB-FIX 2026-12-14 doubao: fix github.com resolve', "$ip github.com")
  Set-Content -LiteralPath $hosts -Value $all -Encoding ASCII
  ipconfig /flushdns | Out-Null
  Start-Sleep -Milliseconds 600
}

function Test-Live {
  $ok = 0
  for ($i = 0; $i -lt 2; $i++){
    $c = & curl.exe -s -o NUL -w "%{http_code} %{time_total}" --max-time 8 https://github.com 2>$null
    if ($c -match '^200\s') { $ok++ }
    Start-Sleep -Milliseconds 300
  }
  return $ok
}

L '--- selfheal start ---'

$curLine = (Get-Content -LiteralPath $hosts | Where-Object { $_ -match '^\s*[\d\.]+\s+github\.com\s*$' } | Select-Object -First 1)
$curIP = ''
if ($curLine) { $curIP = ($curLine -split '\s+')[0] }
if ($curIP -eq '') { L '当前 hosts: (无)' } else { L "当前 hosts: $curIP" }

if ($curIP -ne '') {
  $live1 = Test-Live
  if ($live1 -eq 2) {
    L "当前 IP $curIP 仍可用（2/2），无需改写"
    L '--- selfheal end ---'
    exit 0
  }
  if ($live1 -eq 1) {
    # 只有 1/2 通过时再补测两轮，避免瞬时抖动误判导致频繁换线
    $live2 = Test-Live
    if ($live2 -eq 2) {
      L "当前 IP $curIP 基本可用（补测 2/2），保持不动"
      L '--- selfheal end ---'
      exit 0
    }
  }
  L "当前 IP $curIP 已失效，开始选新节点"
}

# 只保留最近 10 个 hosts 备份，避免备份堆积
$oldBk = Get-ChildItem -LiteralPath $bkDir -Filter 'hosts_backup_*.txt' | Sort-Object LastWriteTime -Descending | Select-Object -Skip 10
if ($oldBk) { $oldBk | Remove-Item -Force -ErrorAction SilentlyContinue }

$found = @()
foreach ($ip in $pool) {
  if ($found.Count -ge 5) { break }
  $c = & curl.exe -s -o NUL -w "%{http_code} %{time_total}" --max-time 4 --resolve "github.com:443:$ip" https://github.com 2>$null
  if ($c -match '^200\s') {
    $sec = [double](($c -split '\s+')[1])
    $found += [pscustomobject]@{ IP = $ip; Sec = $sec }
  }
}

if ($found.Count -eq 0) {
  L 'WARN: 本轮探测无可用节点，保持 hosts 现状，等下一轮'
  L '--- selfheal end ---'
  exit 2
}

$ranked = $found | Sort-Object Sec
$desc = ($ranked | ForEach-Object { "$($_.IP)/$([math]::Round($_.Sec,1))s" }) -join ', '
L "初测可用节点 $($ranked.Count) 个：$desc"

$adopted = ''
$tried = 0
foreach ($cand in $ranked) {
  if ($tried -ge $MaxTry) { break }
  $tried++
  Copy-Item -LiteralPath $hosts -Destination (Join-Path $bkDir ("hosts_backup_" + (Get-Date -Format 'yyyyMMdd_HHmmss') + ".txt")) -Force
  Write-HostsIP $cand.IP
  $live = Test-Live
  L ("尝试 {0}（初测 {1:N1}s）实测 {2}/2" -f $cand.IP, $cand.Sec, $live)
  if ($live -eq 2) { $adopted = $cand.IP; break }
}

if ($adopted -eq '') {
  L 'ERROR: 候选均未通过两次实测，保留最后一次写入，等下一轮重试'
  L '--- selfheal end ---'
  exit 3
}

$v = & curl.exe -s -o NUL -w "%{http_code} %{time_total}" --max-time 10 https://github.com
L "定型节点 $adopted，校验 https://github.com => $v"
L '--- selfheal end ---'
exit 0