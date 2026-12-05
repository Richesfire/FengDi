"""在"验证副本"里做导入/测试，绝不碰正在编辑的工程目录。

用法：
    python tools/verify.py                 # 同步副本 + 导入 + 启动检查
    python tools/verify.py --smoke         # 副本里跑动作冒烟
    python tools/verify.py --gate          # 副本里跑六项功能测试（推送闸门用）

原理：
    - 代码镜像到 %TEMP%\\fengdi_verify（排除 .godot / game/data / artifacts）
    - game/data 用目录联接指向真实数据（不复制 1.15 GB）
    - 所有 godot --import / 场景运行都在副本里执行
    - 工程目录里不会出现第二个 Godot 实例，`.godot` 缓存不会被抢
"""
import argparse
import os
import shutil
import subprocess
import sys
import tempfile
import time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
COPY = os.path.join(tempfile.gettempdir(), "fengdi_verify")
GODOT_CANDIDATES = [
    r"C:\Program Files (x86)\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe",
    r"C:\Program Files\Godot\godot.exe",
    r"C:\Program Files (x86)\Godot\godot.exe",
]
SKIP_DIRS = {".godot", "artifacts", "__pycache__"}

# 六项功能测试：名称 / 参数 / 成功标志 / 失败标志
GATE_TESTS = [
    ("citytest", "--citytest", "起伏"),
    ("seamtest", "--seamtest", "接缝"),
    ("probe", "--probe", "峰顶"),
    ("selftest", "--selftest", "全部通过"),
    ("maptest", "--maptest", "相关"),
    ("bugtest", "--bugtest", "全部通过"),
]


def godot_exe():
    env = os.environ.get("GODOT_EXE")
    if env and os.path.exists(env):
        return env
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
    real_data = os.path.join(ROOT, "game", "data")
    link = os.path.join(COPY, "game", "data")
    if os.path.isdir(real_data):
        # 目录联接可能因为上一个 Godot 进程还占着句柄而失败：重试一次，仍失败就明确报错
        for attempt in range(2):
            if os.path.isdir(link):
                break
            subprocess.run(["cmd", "/c", "mklink", "/J", link, real_data], capture_output=True)
            if not os.path.isdir(link):
                time.sleep(0.5)
        if not os.path.isdir(link):
            sys.exit("副本的 game/data 联接创建失败（可能有 Godot 进程还占着文件），关掉后再试")
    print("副本就绪:", COPY)


def run(args, timeout=600):
    exe = godot_exe()
    p = subprocess.run([exe, "--headless", "--path", os.path.join(COPY, "game")] + args,
                       capture_output=True, text=True, encoding="utf-8", errors="replace",
                       timeout=timeout)
    return (p.stdout or "") + (p.stderr or "")


def run_gate() -> int:
    """六项功能测试，全部通过返回 0。"""
    mirror()
    print("---- import ----")
    out = run(["--import"], timeout=900)
    errs = [l for l in out.splitlines() if "ERROR" in l]
    print("导入错误:", len(errs))
    for l in errs[:5]:
        print("  ", l.strip())
    if errs:
        print("[闸门] 导入有错，先修导入再推")
        return 1

    fails = []
    for name, arg, expect in GATE_TESTS:
        out = run(["--quit-after", "4000", "--", "--start", "--fresh", arg], timeout=900)
        ok = (expect in out) and ("有失败项" not in out) and ("FAIL" not in out)
        print(("  {:<10} PASS" if ok else "  {:<10} FAIL").format(name))
        if not ok:
            fails.append(name)
            tail = [l.strip() for l in out.splitlines() if "回归" in l or "FAIL" in l][-6:]
            for l in tail:
                print("      ", l)
    if fails:
        print("[闸门] %d 项失败，拒绝推送：%s" % (len(fails), ", ".join(fails)))
        return 1
    print("[闸门] 六项全过")
    return 0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--boot", action="store_true")
    ap.add_argument("--smoke", action="store_true")
    ap.add_argument("--tests", action="store_true")
    ap.add_argument("--gate", action="store_true", help="六项功能测试（推送闸门）")
    a = ap.parse_args()

    if a.gate:
        sys.exit(run_gate())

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
        out = run(["--quit-after", "9000", "res://scenes/tests/action_smoke.tscn", "--", "--smoke"],
                  timeout=900)
        lines = [l.strip() for l in out.splitlines() if "冒烟" in l]
        if not lines:
            print("  （没抓到冒烟输出，最后 15 行）")
            for l in out.splitlines()[-15:]:
                print("   ", l.strip())
        for l in lines:
            print(" ", l)


if __name__ == "__main__":
    main()
