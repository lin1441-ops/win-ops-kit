param(
    [int]$RetentionDays = 7,
    [switch]$DryRun,
    [string]$SourceDir = '',
    [string]$DstDir = ''
)

$ErrorActionPreference = 'Stop'
$archiveRoot = Join-Path $env:LOCALAPPDATA 'log-archive'
$src     = if ($SourceDir) { $SourceDir } else { Join-Path $env:LOCALAPPDATA 'Doubao\User Data\sdk_storage\log' }
$dstRoot = if ($DstDir) { $DstDir } else { Join-Path $archiveRoot 'doubao' }
$logFile = Join-Path $archiveRoot 'archive_log.txt'

function Write-Log([string]$msg) {
    $line = "{0}  {1}" -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'), $msg
    Add-Content -LiteralPath $logFile -Value $line -Encoding utf8
}

if (-not (Test-Path -LiteralPath $dstRoot)) {
    New-Item -ItemType Directory -Path $dstRoot -Force | Out-Null
}
$logDir = Split-Path -Parent $logFile
if (-not (Test-Path -LiteralPath $logDir)) {
    New-Item -ItemType Directory -Path $logDir -Force | Out-Null
}
if (-not (Test-Path -LiteralPath $logFile)) {
    New-Item -ItemType File -Path $logFile | Out-Null
}

if (-not (Test-Path -LiteralPath $src)) {
    Write-Log "SKIP: source dir not found: $src"
    return
}

$cutoff = (Get-Date).AddDays(-$RetentionDays)
$candidates = Get-ChildItem -LiteralPath $src -File -Force -ErrorAction SilentlyContinue |
    Where-Object { $_.LastWriteTime -lt $cutoff }

if (-not $candidates) {
    Write-Log ("NOTHING: no file older than {0} days" -f $RetentionDays)
    return
}

$stamp = (Get-Date).ToString('yyyyMMdd-HHmmss')
$zipPath = Join-Path $dstRoot ("doubao-logs-$stamp.zip")

if ($DryRun) {
    Write-Log ("DRYRUN: cutoff={0:yyyy-MM-dd HH:mm} candidates={1}" -f $cutoff, $candidates.Count)
    foreach ($f in $candidates) {
        Write-Log ("DRYRUN would archive {0,10:N2} MB  {1}" -f ($f.Length / 1MB), $f.Name)
    }
    return
}

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$added = @{}
$failed = @{}
$fs = [IO.File]::Open($zipPath, [IO.FileMode]::CreateNew, [IO.FileAccess]::ReadWrite)
$zip = New-Object System.IO.Compression.ZipArchive($fs, [System.IO.Compression.ZipArchiveMode]::Create)

try {
    foreach ($f in $candidates) {
        $in = $null
        try {
            # 共享读打开，避免应用占用导致失败
            $in = [IO.File]::Open($f.FullName, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
            $entry = $zip.CreateEntry($f.Name, [System.IO.Compression.CompressionLevel]::Optimal)
            $out = $entry.Open()
            try {
                $in.CopyTo($out)
            }
            finally {
                $out.Dispose()
            }
            $added[$f.FullName] = $f.Length
        }
        catch {
            $failed[$f.FullName] = $_.Exception.Message
        }
        finally {
            if ($in) { $in.Dispose() }
        }
    }
}
finally {
    $zip.Dispose()
    $fs.Dispose()
}

# 校验压缩包
$entryCount = 0
$entryBytes = 0
try {
    $za = [System.IO.Compression.ZipFile]::OpenRead($zipPath)
    try {
        $entryCount = $za.Entries.Count
        foreach ($e in $za.Entries) { $entryBytes += $e.Length }
    }
    finally { $za.Dispose() }
}
catch {
    Write-Log ("ABORT: zip verification failed, nothing deleted. {0}" -f $_.Exception.Message)
    return
}

if ($added.Count -eq 0) {
    Write-Log "NOTHING_ADDED: all files failed to read, zip removed"
    Remove-Item -LiteralPath $zipPath -Force -ErrorAction SilentlyContinue
    return
}

if ($entryCount -ne $added.Count) {
    Write-Log ("ABORT: entry mismatch zip={0} added={1}, nothing deleted" -f $entryCount, $added.Count)
    return
}

$okBytes = 0
$okFiles = 0
foreach ($k in $added.Keys) {
    $srcSize = $added[$k]
    try {
        Remove-Item -LiteralPath $k -Force -ErrorAction Stop
        $okFiles++
        $okBytes += $srcSize
    }
    catch {
        Write-Log ("KEEP: delete failed {0} :: {1}" -f $k, $_.Exception.Message)
    }
}

foreach ($k in $failed.Keys) {
    Write-Log ("SKIP: read failed {0} :: {1}" -f $k, $failed[$k])
}

$zipMB = (Get-Item -LiteralPath $zipPath).Length / 1MB
Write-Log ("DONE: archived {0} files {1:N2} MB -> {2} ({3:N2} MB), deleted={4}, failed={5}" -f `
        $added.Count, ($okBytes / 1MB), (Split-Path $zipPath -Leaf), $zipMB, $okFiles, $failed.Count)

if ($failed.Count -gt 0 -and $okFiles -eq 0) {
    Remove-Item -LiteralPath $zipPath -Force -ErrorAction SilentlyContinue
}
