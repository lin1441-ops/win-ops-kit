# -*- coding: utf-8 -*-
# S1: installer / updater residual cleanup (zero-value packages only)
# Scope: user profile only. Keeps updater program binaries, client bodies, runtimes.
# Audit: D:\cleanup_audit\s1_run.txt
import os, time, ctypes, sys

DRY = "--dry" in sys.argv
HOME = os.path.expanduser("~")
LOCAL = os.path.join(HOME, "AppData", "Local")
DL = os.path.join(HOME, "Downloads")
AUDIT = r"D:\cleanup_audit\s1_run.txt"
STAMP = time.strftime("%Y-%m-%d %H:%M:%S")
INSTALLER_EXT = (".exe", ".msi", ".blockmap", ".nupkg", ".7z", ".zip")
KEEP_NAME_MARK = ("updater", "update.exe")

log = []
def L(m): log.append(m)

freed = 0; deleted = 0; skipped = 0; kept = 0

def free_gb():
    v = ctypes.c_ulonglong(0)
    ctypes.windll.kernel32.GetDiskFreeSpaceExW("C:\\", None, None, ctypes.byref(v))
    return v.value / 1024**3

def is_program_body(name):
    n = name.lower()
    return n in ("updater.exe", "update.exe") or ("updater" in n and n.endswith(".exe"))

def safe_delete(fp):
    global freed, deleted, skipped
    try:
        sz = os.stat(fp).st_size
        if DRY:
            freed += sz; deleted += 1
            L(f"  [DRY] {sz/1024**2:8.2f}MB  {fp}")
            return True
        os.remove(fp)
        freed += sz; deleted += 1
        L(f"  DEL {sz/1024**2:8.2f}MB  {fp}")
        return True
    except Exception as e:
        skipped += 1
        L(f"  SKIP {fp} :: {type(e).__name__} {e}")
        return False

L(f"=== S1 run {STAMP}  C free={free_gb():.2f}GB ===")

# 1. updater dirs: remove installer/pending/download copies only
L("[1] updater residual copies")
try:
    updaters = [d for d in os.listdir(LOCAL) if d.lower().endswith("updater")]
except Exception as e:
    updaters = []
    L(f"  list Local failed: {e}")

for d in sorted(updaters):
    base = os.path.join(LOCAL, d)
    if not os.path.isdir(base): continue
    for dp, dn, fn in os.walk(base, onerror=lambda e: None):
        rel = os.path.relpath(dp, base).lower()
        in_copy_zone = any(k in rel for k in ("pending", "installer", "download", "cache"))
        for f in fn:
            if not f.lower().endswith(INSTALLER_EXT): continue
            fp = os.path.join(dp, f)
            if is_program_body(f):
                kept += 1
                continue
            if in_copy_zone:
                safe_delete(fp)
            else:
                kept += 1

# 2. Doubao update_download packages
L("[2] Doubao update_download")
for ud in (os.path.join(LOCAL, "Doubao", "update_download"),
           os.path.join(LOCAL, "Doubao", "User Data", "update_download")):
    if not os.path.isdir(ud): continue
    for dp, dn, fn in os.walk(ud, onerror=lambda e: None):
        for f in fn:
            if f.lower().endswith(INSTALLER_EXT):
                safe_delete(os.path.join(dp, f))

# 3. Downloads root: stale installers older than 24h, keep recordings
L("[3] Downloads stale installers (>24h)")
cutoff = time.time() - 24*3600
if os.path.isdir(DL):
    for f in os.listdir(DL):
        fp = os.path.join(DL, f)
        if not os.path.isfile(fp): continue
        if not f.lower().endswith(INSTALLER_EXT): continue
        if "screenrecording" in f.lower(): continue
        try:
            mt = os.stat(fp).st_mtime
        except Exception:
            continue
        if mt < cutoff:
            safe_delete(fp)
        else:
            kept += 1
            L(f"  KEEP recent {fp}")

L(f"=== SUMMARY deleted={deleted} freed={freed/1024**3:.3f}GB skipped={skipped} kept={kept} ===")
L(f"=== END C free={free_gb():.2f}GB ===")

os.makedirs(os.path.dirname(AUDIT), exist_ok=True)
with open(AUDIT, "a", encoding="utf-8") as fh:
    fh.write("\n".join(log) + "\n")
print("S1 done", deleted, f"{freed/1024**3:.3f}GB", "skipped", skipped)
