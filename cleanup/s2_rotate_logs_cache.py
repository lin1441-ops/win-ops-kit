# -*- coding: utf-8 -*-
# S2: log rotation (7-day retention) + cache purge (content only, dirs kept)
# Audit: D:\cleanup_audit\s2_run.txt
import os, time, ctypes, sys, glob

DRY = "--dry" in sys.argv
HOME = os.path.expanduser("~")
LOCAL = os.path.join(HOME, "AppData", "Local")
ROAM = os.path.join(HOME, "AppData", "Roaming")
AUDIT = r"D:\cleanup_audit\s2_run.txt"
RETENTION_DAYS = 7
STAMP = time.strftime("%Y-%m-%d %H:%M:%S")

log = []
def L(m): log.append(m)

freed = 0; deleted = 0; skipped = 0; kept = 0

def free_gb():
    v = ctypes.c_ulonglong(0)
    ctypes.windll.kernel32.GetDiskFreeSpaceExW("C:\\", None, None, ctypes.byref(v))
    return v.value / 1024**3

# 1. log dirs: delete files older than retention
LOG_DIRS = [
    os.path.join(LOCAL, "Doubao", "User Data", "sdk_storage", "log"),
    os.path.join(ROAM, "qianfan-desktop-app", "log"),
    os.path.join(ROAM, "qianfan-desktop-app", "logs"),
]

# 2. cache dirs: purge contents, keep the folder
CACHE_DIRS = [
    os.path.join(LOCAL, "pip", "cache"),
    os.path.join(LOCAL, "uv", "cache"),
    os.path.join(LOCAL, "pnpm-cache"),
    os.path.join(LOCAL, "npm-cache"),
    os.path.join(LOCAL, "Doubao", "User Data", "Default", "Code Cache"),
    os.path.join(LOCAL, "Doubao", "User Data", "Default", "GPUCache"),
    os.path.join(LOCAL, "Doubao", "User Data", "Default", "Cache"),
]

def del_file(fp):
    global freed, deleted, skipped
    try:
        sz = os.stat(fp).st_size
        if DRY:
            freed += sz; deleted += 1
            L(f"  [DRY] {sz/1024**2:8.2f}MB  {fp}")
            return
        os.remove(fp)
        freed += sz; deleted += 1
        L(f"  DEL {sz/1024**2:8.2f}MB  {fp}")
    except Exception as e:
        skipped += 1
        L(f"  SKIP {fp} :: {type(e).__name__} {e}")

L(f"=== S2 run {STAMP} retention={RETENTION_DAYS}d C free={free_gb():.2f}GB ===")
cutoff = time.time() - RETENTION_DAYS*86400

L("[1] logs older than retention")
for d in LOG_DIRS:
    if not os.path.isdir(d):
        L(f"  MISS {d}"); continue
    L(f"  DIR {d}")
    for dp, dn, fn in os.walk(d, onerror=lambda e: None):
        for f in fn:
            fp = os.path.join(dp, f)
            try:
                mt = os.stat(fp).st_mtime
            except Exception:
                continue
            if mt < cutoff:
                del_file(fp)
            else:
                kept += 1

L("[2] cache contents purge")
for d in CACHE_DIRS:
    if not os.path.isdir(d):
        L(f"  MISS {d}"); continue
    L(f"  DIR {d}")
    for dp, dn, fn in os.walk(d, onerror=lambda e: None):
        for f in fn:
            del_file(os.path.join(dp, f))

L(f"=== SUMMARY deleted={deleted} freed={freed/1024**3:.3f}GB skipped={skipped} kept_recent={kept} ===")
L(f"=== END C free={free_gb():.2f}GB ===")

os.makedirs(os.path.dirname(AUDIT), exist_ok=True)
with open(AUDIT, "a", encoding="utf-8") as fh:
    fh.write("\n".join(log) + "\n")
print("S2 done", deleted, f"{freed/1024**3:.3f}GB", "skipped", skipped)
