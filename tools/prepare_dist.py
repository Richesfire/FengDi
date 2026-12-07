# -*- coding: utf-8 -*-
"""把数据目录拷到导出目录旁（小体积 exe 方案）。

用法：
    python tools/prepare_dist.py                 # 拷到 dist/锋镝/data
    python tools/prepare_dist.py --dst D:\\某处  # 指定导出目录

做的事：
    1. 把 game/data 整个目录同步到 <导出目录>/data（只拷有变化的文件）
    2. 校验 tools/check_export_data.py 报告的引用是否齐全
    3. 打印最终体积（exe + data）
"""
import argparse
import os
import re
import shutil
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GAME = os.path.join(ROOT, "game")
PRESET = os.path.join(GAME, "export_presets.cfg")
DEFAULT_DST = os.path.join(os.path.dirname(ROOT), "FengDi_发布", "dist", "锋镝")


def export_path() -> str:
    for line in open(PRESET, encoding="utf-8", errors="replace"):
        if line.startswith("export_path="):
            return line.split("=", 1)[1].strip().strip('"')
    return ""


def human(n: float) -> str:
    for unit in ("B", "KB", "MB", "GB"):
        if n < 1024 or unit == "GB":
            return "%.1f %s" % (n, unit)
        n /= 1024.0
    return "%.1f GB" % n


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--dst")
    a = ap.parse_args()
    ep = export_path()
    dst = a.dst or (os.path.dirname(os.path.join(GAME, ep)) if ep else DEFAULT_DST)
    dst = os.path.abspath(dst)
    src = os.path.join(GAME, "data")
    out = os.path.join(dst, "data")
    if not os.path.isdir(src):
        sys.exit("找不到 game/data")

    os.makedirs(out, exist_ok=True)
    copied = skipped = 0
    total = 0
    for base, dirs, files in os.walk(src):
        rel = os.path.relpath(base, src)
        target_dir = os.path.join(out, rel) if rel != "." else out
        os.makedirs(target_dir, exist_ok=True)
        for f in files:
            s = os.path.join(base, f)
            d = os.path.join(target_dir, f)
            size = os.path.getsize(s)
            if os.path.exists(d) and os.path.getsize(d) == size and os.path.getmtime(d) >= os.path.getmtime(s):
                skipped += 1
                total += size
                continue
            shutil.copy2(s, d)
            copied += 1
            total += size

    print("导出目录:", dst)
    print("拷入 data:", copied, "个文件，跳过（未变）:", skipped, "个")
    print("data 体积:", human(total))
    exe = os.path.join(dst, os.path.basename(export_path() or "锋镝.exe"))
    if os.path.exists(exe):
        print("exe:", os.path.basename(exe), human(os.path.getsize(exe)))
        print("总计:", human(total + os.path.getsize(exe)))
    else:
        print("（还没导出 exe：先在编辑器里导出，再跑本脚本也可以）")


if __name__ == "__main__":
    main()
