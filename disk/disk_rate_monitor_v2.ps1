# DiskRateMonitor v2: read-only sampling + burst / low-disk / 24h-loss alerts
# Writes: disk_rate.csv, disk_rate_state.json, disk_rate_run.txt under $LogDir
param([string]$LogDir = (Join-Path $env:LOCALAPPDATA 'disk-rate-monitor'))
$ErrorActionPreference = 'Stop'
$logDir = $LogDir
$csv = Join-Path $logDir 'disk_rate.csv'
$stateFile = Join-Path $logDir 'disk_rate_state.json'
$runLog = Join-Path $logDir 'disk_rate_run.txt'

$LOW_DISK_GB = 20.0
$BURST_MB = 500
$DAY_LOSS_GB = 5.0

if (-not (Test-Path -LiteralPath $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }

function Get-DirBytes([string]$p) {
    if (-not (Test-Path -LiteralPath $p)) { return 0 }
    $s = Get-ChildItem -LiteralPath $p -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum
    if ($null -eq $s.Sum) { return 0 }
    return [double]$s.Sum
}
function Get-FileBytes([string]$p) {
    if (-not (Test-Path -LiteralPath $p)) { return 0 }
    return [double](Get-Item -LiteralPath $p -Force).Length
}

$targets = [ordered]@{
    'WinREAgent'    = @{ kind = 'dir';  path = 'C:\$WinREAgent' }
    'WU_Download'   = @{ kind = 'dir';  path = 'C:\Windows\SoftwareDistribution\Download' }
    'Logs_MoSetup'  = @{ kind = 'dir';  path = 'C:\Windows\Logs\MoSetup' }
    'Logs_CBS'      = @{ kind = 'dir';  path = 'C:\Windows\Logs\CBS' }
    'Chrome_App'    = @{ kind = 'dir';  path = 'C:\Program Files\Google\Chrome\Application' }
    'GoogleUpdater' = @{ kind = 'dir';  path = 'C:\Program Files (x86)\Google\GoogleUpdater' }
    'QF_Pending'    = @{ kind = 'dir';  path = (Join-Path $env:LOCALAPPDATA 'qianfan-desktop-app-updater') }
    'DoubaoCache'   = @{ kind = 'dir';  path = (Join-Path $env:LOCALAPPDATA 'Doubao\User Data\Default\Cache') }
    'AutoClawData'  = @{ kind = 'dir';  path = (Join-Path $env:APPDATA 'AutoClaw-official') }
}

$prev = $null
if (Test-Path -LiteralPath $stateFile) {
    try { $prev = Get-Content -LiteralPath $stateFile -Raw -Encoding UTF8 | ConvertFrom-Json } catch { $prev = $null }
}

$now = Get-Date
$free = (Get-PSDrive C).Free

$vals = [ordered]@{}
foreach ($k in $targets.Keys) {
    $t = $targets[$k]
    if ($t.kind -eq 'file') { $vals[$k] = Get-FileBytes $t.path } else { $vals[$k] = Get-DirBytes $t.path }
}

$deltaMB = $null
if ($null -ne $prev -and $null -ne $prev.free) { $deltaMB = [math]::Round(([double]$prev.free - [double]$free) / 1MB, 1) }
$burst = ''
if ($null -ne $deltaMB -and $deltaMB -ge $BURST_MB) { $burst = 'BURST' }

$freeGB = [math]::Round($free / 1GB, 3)
$lowDisk = if ($freeGB -lt $LOW_DISK_GB) { 'LOWDISK' } else { '' }

# 24h net loss from csv history
$dayLostGB = $null
$burstDay = ''
if (Test-Path -LiteralPath $csv) {
    try {
        $rows = Import-Csv -LiteralPath $csv
        $target = $now.AddHours(-24)
        $best = $null; $bestDiff = [double]::MaxValue
        foreach ($r in $rows) {
            $rt = [datetime]$r.time
            $diff = [math]::Abs(($rt - $target).TotalMinutes)
            if ($diff -lt $bestDiff) { $bestDiff = $diff; $best = $r }
        }
        if ($null -ne $best -and $best.free_gb) {
            $old = [double]$best.free_gb
            $dayLostGB = [math]::Round($old - $freeGB, 2)
            if ($dayLostGB -ge $DAY_LOSS_GB) { $burstDay = 'BURST_DAY' }
        }
    } catch { }
}

$cols = @('time','free_gb','delta_lost_mb','burst','lowdisk','day_lost_gb','burst_day','min_since_last')
foreach ($k in $vals.Keys) { $cols += $k + '_gb' }

$row = @($now.ToString('yyyy-MM-dd HH:mm:ss'))
$row += $freeGB
$row += $(if ($null -eq $deltaMB) { '' } else { $deltaMB })
$row += $burst
$row += $lowDisk
$row += $(if ($null -eq $dayLostGB) { '' } else { $dayLostGB })
$row += $burstDay
$row += $(if ($null -ne $prev -and $null -ne $prev.time) { [math]::Round(($now - [datetime]$prev.time).TotalMinutes, 1) } else { '' })
foreach ($k in $targets.Keys) { $row += [math]::Round($vals[$k] / 1GB, 3) }

$line = ($row | ForEach-Object { [string]$_ }) -join ','
if (-not (Test-Path -LiteralPath $csv)) {
    [IO.File]::WriteAllText($csv, (($cols -join ',') + "`r`n"), (New-Object Text.UTF8Encoding $true))
}
[IO.File]::AppendAllText($csv, ($line + "`r`n"), (New-Object Text.UTF8Encoding $true))

$st = [ordered]@{ time = $now.ToString('yyyy-MM-dd HH:mm:ss'); free = $free }
foreach ($k in $vals.Keys) { $st[$k] = $vals[$k] }
[IO.File]::WriteAllText($stateFile, ($st | ConvertTo-Json -Depth 3), (New-Object Text.UTF8Encoding $false))

$alert = @()
if ($burst) { $alert += $burst }
if ($lowDisk) { $alert += $lowDisk }
if ($burstDay) { $alert += $burstDay }
$alertTag = if ($alert.Count) { ' [' + ($alert -join ' ') + ']' } else { '' }
$note = ("[" + $now.ToString('yyyy-MM-dd HH:mm:ss') + "] free=" + $freeGB + "GB deltaMB=" + $deltaMB + " dayLostGB=" + $dayLostGB + $alertTag)
[IO.File]::AppendAllText($runLog, ($note + "`r`n"), (New-Object Text.UTF8Encoding $false))
