# win-ops-kit

一组自用的 Windows 运维小工具：修 GitHub 连不上、盯磁盘增长、轮转日志缓存、追查弹窗来源。全部只读或可回滚，不做破坏性操作。

写在前面：这些脚本来自一台真实在用的机器，是为了解决具体故障写的，不是通用框架。路径默认走 `%LOCALAPPDATA%`，可按需用参数覆盖。

## 目录

### `github-fix/` — GitHub 域名解析自愈

国内访问 github.com 经常解析到不可达的节点，表现为白屏或超时，而 api.github.com、githubassets 却正常。

- `github_hosts_selfheal.ps1` — 核心脚本。先测当前 hosts 里的 IP 是否还活着（2/2 才算活，1/2 会补测避免抖动误判）；失效则探测候选 IP 池，逐个"写入后连测两次"通过才定型，自动备份 hosts（只留最近 10 份）。
- `register_github_selfheal_task.ps1` — 注册计划任务：登录时 + 每 30 分钟跑一次，最高权限（写 hosts 需要）。
- `repair-github.cmd` — 桌面级一键修复按钮，双击 → UAC → 等 10–40 秒。

**必须知道的限制**：hosts 固定 IP 只能缓解，不能根治。GFW 对边缘节点的封锁是波动的，同一 IP 可能半小时前 200、半小时后就 000。这个方案的价值在于把"人肉找 IP"变成自动恢复，但切换瞬间仍可能白屏一次，刷新即可。要真正稳定只有走代理。

```powershell
# 管理员 PowerShell
.\register_github_selfheal_task.ps1 -IntervalMinutes 30
# 立即手动跑一次
.\github_hosts_selfheal.ps1
```

### `disk/` — 磁盘增速监控

`disk_rate_monitor_v2.ps1` 只读采样指定目录体积与 C 盘剩余空间，写入 CSV，并判断三类异常：突发增长（默认 500MB/次）、低空间（<20GB）、24 小时净流失（>5GB）。适合查"C 盘为什么又少了 20G"这类问题——先有基线，才能归因。

```powershell
.\disk_rate_monitor_v2.ps1 -LogDir 'D:\_logs'
```

监控目标清单在脚本内 `$targets` 里，按自己机器的实际热点改。

### `logs/` — 应用日志归档

`archive_doubao_logs.ps1` 把应用日志按保留天数搬进归档目录，默认 7 天、支持 `-DryRun` 先看要动哪些文件。

```powershell
.\archive_doubao_logs.ps1 -RetentionDays 7 -DryRun
```

### `cleanup/` — 更新器与缓存轮转

- `s1_cleanup_installers.py` — 清理更新器残留的安装包（Downloaded Installations、各类 `*updater*` 缓存目录），默认 dry-run。
- `s2_rotate_logs_cache.py` — 按期限轮转日志与缓存目录。

两者都先打印候选清单，确认后再加执行参数。

### `monitors/` — 弹窗溯源

- `console_window_watch.ps1` — 监控并记录新出现的控制台窗口（标题、路径、父进程），用于定位"黑框一闪而过"的来源。
- `cmdspawn_watch.ps1` — 记录 `cmd.exe` / `powershell.exe` 的拉起事件及命令行。

## 安全边界

- 除写 hosts 与创建计划任务外，全部为只读采样
- 不修改系统核心文件，不删系统目录
- 清理类脚本默认 dry-run，需显式确认才执行
- 所有脚本不包含任何硬编码凭据；如需 API key 请走环境变量

## License

MIT