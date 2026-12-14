# 磁盘速率监控（DiskRateMonitor）运维说明

## 它是什么

一个只读采集脚本，由 Windows 计划任务每 10 分钟跑一次，把一个采样点追加到 CSV。**它不删除、不移动、不改名任何文件**，只做 `Get-ChildItem`/`Get-Item` 读元数据。

- 脚本：`D:\豆包\_tools\disk_rate_monitor.ps1`（**必须保持 UTF-8 with BOM**，否则 PowerShell 5.1 会把中文路径读成乱码、静默不写）
- 数据：`D:\豆包\_logs\disk_rate.csv`（UTF-8 BOM，Excel 可直接打开）
- 状态：`D:\豆包\_logs\disk_rate_state.json`（上一轮的自由空间，用于算增量）
- 运行流水：`D:\豆包\_logs\disk_rate_run.txt`（每次一行，失败时也留痕）
- 计划任务：`DiskRateMonitor`，每 10 分钟，静默窗口，执行时限 5 分钟，不占用对话额度

## CSV 字段

| 字段 | 含义 |
|---|---|
| `time` | 采样时间 |
| `free_gb` | C 盘剩余空间（GB） |
| `delta_lost_mb` | 与上一采样相比**减少**了多少 MB（正数=变少了，负数=空间回升） |
| `burst` | 当次减少 ≥500MB 时写 `BURST`，否则留空 |
| `min_since_last` | 距上一采样多少分钟（任务被跳过时会明显偏大） |
| `WinREAgent_gb` | `C:\$WinREAgent`（Windows 更新恢复暂存） |
| `WU_Download_gb` | `C:\Windows\SoftwareDistribution\Download`（更新包下载缓存） |
| `Logs_MoSetup_gb` | `C:\Windows\Logs\MoSetup`（`UpdateAgent.Old.log` 所在，从不自动清理） |
| `Logs_CBS_gb` | `C:\Windows\Logs\CBS`（组件安装日志） |
| `Chrome_App_gb` | `Chrome\Application`（新旧版本共存的整包） |
| `GoogleUpdater_gb` | GoogleUpdater（含 `crx_cache`） |
| `QF_Pending_gb` | 千帆更新器目录（含 `pending` 待装包） |
| `DoubaoCache_gb` | 豆包 `Cache` |
| `AutoClawDB_gb` | AutoClaw `runtime.sqlite`（单个 append-only 数据库） |

## 怎么用

- **看趋势**：直接开 CSV，`free_gb` 列就是 C 盘曲线；`delta_lost_mb` 为负说明系统在回收。
- **抓现场**：`burst` 非空的行就是一次脉冲的时间点；把该行与后面 8 个目录列对比，哪一列涨了就是它。
- **让我分析**：跟我说「查监控」，我读 CSV 做归因。

## 已知边界

1. 采集只覆盖 8 个已定位热点 + 总剩余空间，**不是全盘台账**。若脉冲来源不在这些目录内，`burst` 会标出来但单列对不上——这时需要我跑一次全盘分窗扫描（`D:\豆包\_tools\scan_window.py`，约 5 分钟）。
2. 自由空间的减少 ≠ 净增长。浏览器/AI 客户端的缓存是反复覆写的（实测写入吞吐 16GB/小时但稳态净增长为 0），所以 `delta_lost_mb` 在 ±100MB 内跳动属常态，不必紧张。
3. 删除文件后空间可能**延后**归还（NTFS delete-pending 句柄），表现为"删了却没涨、过一会儿突然涨"。
4. 计划任务以当前用户交互式登录运行；注销后不跑，重新登录且勾了 `StartWhenAvailable` 会补跑一次。

## 停用 / 删除

```powershell
Get-ScheduledTask -TaskName 'DiskRateMonitor' | Disable-ScheduledTask      # 暂停
Get-ScheduledTask -TaskName 'DiskRateMonitor' | Enable-ScheduledTask       # 恢复
Unregister-ScheduledTask -TaskName 'DiskRateMonitor' -Confirm:$false       # 删除任务
```
删任务不影响已采集的 CSV。

## 手动跑一次

```powershell
& 'D:\豆包\_tools\disk_rate_monitor.ps1'
# 想在计划任务的真实上下文里验证（PS 5.1）：
& 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe' -NoProfile -NonInteractive -ExecutionPolicy Bypass -File 'D:\豆包\_tools\disk_rate_monitor.ps1'
Start-ScheduledTask -TaskName 'DiskRateMonitor'
```
单次耗时约 12 秒。
