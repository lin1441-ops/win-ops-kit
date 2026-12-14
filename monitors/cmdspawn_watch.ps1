# Poll for newly created cmd.exe / conhost.exe processes and log full command line + parent.
# Read-only observation. Runs for N minutes.
param([int]$Minutes = 15)
$ErrorActionPreference = 'SilentlyContinue'
$log = 'D:\cleanup_audit\cmdspawn_log.txt'
$deadline = (Get-Date).AddMinutes($Minutes)

function Line($m) {
    [IO.File]::AppendAllText($log, ("[" + (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + "] " + $m + "`r`n"), (New-Object Text.UTF8Encoding $false))
}

Line ("=== capture start, duration={0}min ===" -f $Minutes)

$seen = @{}
Get-Process -Name cmd -ErrorAction SilentlyContinue | ForEach-Object { $seen[$_.Id] = $true }

while ((Get-Date) -lt $deadline) {
    $procs = Get-Process -Name cmd,conhost -ErrorAction SilentlyContinue
    foreach ($p in $procs) {
        if ($seen.ContainsKey($p.Id)) { continue }
        $seen[$p.Id] = $true
        $ci = Get-CimInstance Win32_Process -Filter ("ProcessId=" + $p.Id)
        if ($null -eq $ci) { continue }
        $parent = Get-CimInstance Win32_Process -Filter ("ProcessId=" + $ci.ParentProcessId)
        $pname = if ($parent) { $parent.Name } else { '?' }
        $pcmd = if ($parent) { $parent.CommandLine } else { '' }
        Line ("NEW {0} pid={1} ppid={2} parent={3}" -f $ci.Name, $ci.ProcessId, $ci.ParentProcessId, $pname)
        Line ("    cmd: " + $ci.CommandLine)
        Line ("    parentcmd: " + $pcmd)
    }
    Start-Sleep -Milliseconds 900
}
Line "=== capture end ==="