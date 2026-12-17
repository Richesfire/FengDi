# -*- coding: utf-8 -*-
"""导出前自检（小体积 exe 方案：数据外置）。

约定：
- exe 里**不打包** `game/data`（导出预设 exclude_filter="data/*"），exe 只有几十 MB
- 运行时由 `scripts/core/game_paths.gd` 解析：编辑器读 `res://data`，导出后读 **exe 同级 data/**
- 发布时把 `game/data` 拷到 exe 旁边（`tools/prepare_dist.py` 会做）

用法：
    python tools/check_export_data.py
    python tools/check_export_data.py --strict   # 有问题退出码 1
"""
import argparse
import fnmatch
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GAME = os.path.join(ROOT, "game")
PRESET = os.path.join(GAME, "export_presets.cfg")

PATH_RE = re.compile(r'GP\.d\("([^"]+)"\)')
IMPORTED_EXT = (".tres", ".tscn", ".gd", ".glb", ".import")


def read(p: str) -> str:
    try:
        return open(p, encoding="utf-8", errors="replace").read()
    except OSError:
        return ""


def preset_filters():
    inc, exc = "", ""
    for line in read(PRESET).splitlines():
        if line.startswith("include_filter="):
            inc = line.split("=", 1)[1].strip().strip('"')
        elif line.startswith("exclude_filter="):
            exc = line.split("=", 1)[1].strip().strip('"')
    return inc, exc


def scan() -> set:
    refs = set()
    for base, dirs, files in os.walk(GAME):
        if ".godot" in base or os.sep + "action" + os.sep in base:
            continue
        for f in files:
            if not f.endswith(".gd"):
                continue
            for m in PATH_RE.finditer(read(os.path.join(base, f))):
                rel = m.group(1)
                if rel.endswith(IMPORTED_EXT):
                    continue
                refs.add(rel)
    return refs


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--strict", action="store_true")
    a = ap.parse_args()

    inc, exc = preset_filters()
    refs = sorted(scan())
    # overlay 是开发时可选的局部高程对照，正式数据以 raw/dem2k.bin 为准。
    absent = [r for r in refs if r != "raw/overlay.json" and not os.path.exists(os.path.join(GAME, "data", r))]
    pats = [x.strip() for x in exc.split(",") if x.strip()]
    # 预设按扩展名排除，不能拿没有扩展名的假路径判断。检查每个实际引用的数据表与大文件。
    external = [r for r in refs if r.endswith((".bin", ".json"))]
    packed = [r for r in external if not any(fnmatch.fnmatch("data/" + r, p) for p in pats)]
    excluded_ok = bool(external) and not packed

    print("导出预设：include=%r  exclude=%r" % (inc, exc))
    print("外置表和二进制文件是否均已排除:", "是" if excluded_ok else "否")
    if packed:
        print("预设未排除:", ", ".join(packed))
    print("脚本引用的 data 文件: %d 个" % len(refs))
    if absent:
        print("本地缺失（导出后也读不到）:")
        for r in absent:
            print("   ", "data/" + r)
    else:
        print("引用的 data 文件本地齐全（导出后从 exe 同级 data/ 读）")
    print()
    print("发布步骤：")
    print("  1. 编辑器里导出（预设已指向 dist/锋镝/锋镝.exe）")
    print("  2. python tools/prepare_dist.py    # 把 game/data 拷到 dist/锋镝/data")
    if a.strict and (absent or not excluded_ok):
        sys.exit(1)


if __name__ == "__main__":
    main()
