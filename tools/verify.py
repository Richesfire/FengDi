"""在"验证副本"里做导入/测试，绝不碰你正在编辑的工程目录。

用法：
    python tools/verify.py                 # 同步副本 + 导入 + 跑冒烟
    python tools/verify.py --boot          # 只做启动检查
    python tools/verify.py --keep          # 保留副本（默认保留）

原理：
    - 代码镜像到 %TEMP%\fengdi_verify（排除 .godot / game/data / artifacts）
    - game/data 用目录联接指向真实数据（不复制 1.18 GB）
    - 所有 godot --import / 场景运行都在副本里执行
    - 你的工程目录不会出现第二个 Godot 实例，`.godot` 缓存不会被抢
"""
import argparse
import os
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
COPY = os.path.join(tempfile.gettempdir(), "fengdi_verify")
GODOT_CANDIDATES = [
    r"C:\Program Files (x86)\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe",
    r"C:\Program Files\Godot\godot.exe",
]
SKIP_DIRS = {".godot", "artifacts", "__pycache__"}


def godot_exe():
    for c in GODOT_CANDIDATES:
        if os.path.exists(c):
            return c
    sys.exit("找不到 Godot，可设环境变量 GODOT_EXE")


def mirror():
    if os.path.isdir(COPY):
        link = os.path.join(COPY, "game", "data")
        if os.path.isdir(link):
            subprocess.run(["cmd", "/c", "rmdir", link], capture_output=True)
        shutil.rmtree(COPY, ignore_errors=True)
    os.makedirs(COPY, exist_ok=True)
    for base, dirs, files in os.walk(ROOT):
        rel = os.path.relpath(base, ROOT)
        if rel == ".":
            rel = ""
        parts = set(rel.split(os.sep)) if rel else set()
        if parts & SKIP_DIRS:
            dirs[:] = []
            continue
        # 跳过 game/data（后面建联接）
        if rel.replace("\\", "/").endswith("game/data"):
            dirs[:] = []
            continue
        dirs[:] = [d for d in dirs if d not in SKIP_DIRS and not (rel == "game" and d == "data")]
        for d in dirs:
            os.makedirs(os.path.join(COPY, rel, d), exist_ok=True)
        for f in files:
            src = os.path.join(base, f)
            dst = os.path.join(COPY, rel, f)
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            try:
                shutil.copy2(src, dst)
            except OSError:
                pass
    # game/data 联接
    real_data = os.path.join(ROOT, "game", "data")
    link = os.path.join(COPY, "game", "data")
    if os.path.isdir(real_data):
        subprocess.run(["cmd", "/c", "mklink", "/J", link, real_data], capture_output=True)
    print("副本就绪:", COPY)


def run(args, timeout=600):
    exe = godot_exe()
    p = subprocess.run([exe, "--headless", "--path", os.path.join(COPY, "game")] + args,
                       capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=timeout)
    return (p.stdout or "") + (p.stderr or "")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--boot", action="store_true")
    ap.add_argument("--smoke", action="store_true")
    ap.add_argument("--tests", action="store_true")
    a = ap.parse_args()
    mirror()
    print("---- import ----")
    out = run(["--import"], timeout=900)
    errs = [l for l in out.splitlines() if "ERROR" in l]
    print("导入错误:", len(errs))
    for l in errs[:5]:
        print("  ", l.strip())
    if a.boot or not (a.smoke or a.tests):
        print("---- boot ----")
        out = run(["--quit-after", "1500", "--", "--start", "--fresh"], timeout=900)
        bad = [l for l in out.splitlines() if "SCRIPT ERROR" in l or "Parse Error" in l]
        print("启动错误:", len(bad))
        for l in bad[:5]:
            print("  ", l.strip())
    if a.smoke:
        print("---- smoke ----")
        out = run(["--quit-after", "9000", "res://scenes/tests/action_smoke.tscn", "--", "--smoke"], timeout=900)
        lines = [l.strip() for l in out.splitlines() if "冒烟" in l]
        if not lines:
            print("  （没抓到冒烟输出，最后 15 行）")
            for l in out.splitlines()[-15:]:
                print("   ", l.strip())
        for l in lines:
            print(" ", l)


if __name__ == "__main__":
    main()
