param([int]$Minutes = 10)
$ErrorActionPreference = 'SilentlyContinue'
$log = 'D:\cleanup_audit\console_window_log.txt'

Add-Type -Namespace W -Name U -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);
public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);
[DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hWnd);
[DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowText(IntPtr hWnd, System.Text.StringBuilder text, int count);
[DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassName(IntPtr hWnd, System.Text.StringBuilder text, int count);
[DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);
'@

function Get-Consoles {
    $res = @{}
    $cb = [W.U+EnumWindowsProc]{
        param($h, $l)
        if ([W.U]::IsWindowVisible($h)) {
            $sb = New-Object System.Text.StringBuilder 512
            [void][W.U]::GetClassName($h, $sb, 512)
            $cls = $sb.ToString()
            if ($cls -eq 'ConsoleWindowClass' -or $cls -eq 'CASCADIA_HOSTING_WINDOW_CLASS' -or $cls -eq 'PseudoConsoleWindow') {
                $tb = New-Object System.Text.StringBuilder 512
                [void][W.U]::GetWindowText($h, $tb, 512)
                $pid_ = 0
                [void][W.U]::GetWindowThreadProcessId($h, [ref]$pid_)
                $key = "$h"
                $res[$key] = @{ cls=$cls; title=$tb.ToString(); pid=$pid_ }
            }
        }
        return $true
    }
    [void][W.U]::EnumWindows($cb, [IntPtr]::Zero)
    return $res
}

function Line($m) {
    [IO.File]::AppendAllText($log, ("[" + (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + "] " + $m + "`r`n"), (New-Object Text.UTF8Encoding $false))
}

Line ("=== console window capture start {0}min ===" -f $Minutes)
$deadline = (Get-Date).AddMinutes($Minutes)
$known = @{}
$first = Get-Consoles
foreach ($k in $first.Keys) { $known[$k] = $true }
Line ("baseline visible consoles = " + $first.Count)
foreach ($k in $first.Keys) {
    $o = $first[$k]
    $p = Get-Process -Id $o.pid -ErrorAction SilentlyContinue
    Line ("  BASE pid={0} proc={1} title='{2}'" -f $o.pid, $(if($p){$p.ProcessName}else{'?'}), $o.title)
}

while ((Get-Date) -lt $deadline) {
    $now = Get-Consoles
    foreach ($k in $now.Keys) {
        if ($known.ContainsKey($k)) { continue }
        $known[$k] = $true
        $o = $now[$k]
        $ci = Get-CimInstance Win32_Process -Filter ("ProcessId=" + $o.pid)
        $parent = if ($ci) { Get-CimInstance Win32_Process -Filter ("ProcessId=" + $ci.ParentProcessId) } else { $null }
        Line ("NEW-WINDOW pid={0} title='{1}' cls={2}" -f $o.pid, $o.title, $o.cls)
        if ($ci) {
            Line ("    cmd: " + $ci.CommandLine)
            if ($parent) { Line ("    parent: " + $parent.Name + " :: " + $parent.CommandLine) }
        }
    }
    Start-Sleep -Milliseconds 700
}
Line "=== capture end ==="