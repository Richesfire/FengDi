# -*- coding: utf-8 -*-
"""导出数据自检：脚本里用 FileAccess 读的 res://data/... 是否都在导出预设里。

背景：`export_filter="all_resources"` 只导出**导入资源**（.png/.tres/.tscn/.gd）。
`data/**/*.bin`、`*.json` 是运行时 FileAccess 读的，不在 include_filter 里就不会进 exe ——
表现就是"编辑器里地图正常，导出后地图一片空白"。

用法：
    python tools/check_export_data.py           # 检查并打印结论
    python tools/check_export_data.py --strict  # 有缺失时退出码 1（可挂进闸门）
"""
import argparse
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GAME = os.path.join(ROOT, "game")
PRESET = os.path.join(GAME, "export_presets.cfg")

# 只认真实路径：不含空格/通配符/格式化占位；导入资源（png/tres/tscn）会被 all_resources 自动导出
PATH_RE = re.compile(r'res://(data/[A-Za-z0-9_./-]+)')
IMPORTED_EXT = (".png", ".tres", ".tscn", ".gd", ".glb", ".import")


def load_include_filter() -> list:
    if not os.path.exists(PRESET):
        return []
    pats = []
    for line in open(PRESET, encoding="utf-8", errors="replace"):
        if line.startswith("include_filter="):
            raw = line.split("=", 1)[1].strip().strip('"')
            for p in raw.split(","):
                p = p.strip()
                if p:
                    pats.append(p)
    return pats


def scan_referenced() -> set:
    refs = set()
    for base, dirs, files in os.walk(GAME):
        if ".godot" in base:
            continue
        for f in files:
            if not f.endswith((".gd", ".tscn", ".tres")):
                continue
            p = os.path.join(base, f)
            try:
                text = open(p, encoding="utf-8", errors="replace").read()
            except OSError:
                continue
            for m in PATH_RE.finditer(text):
                path = m.group(1)
                if path.endswith(IMPORTED_EXT):
                    continue
                refs.add(path)
    return refs


def matches(path: str, patterns: list) -> bool:
    import fnmatch
    return any(fnmatch.fnmatch(path, p) for p in patterns)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--strict", action="store_true")
    a = ap.parse_args()

    pats = load_include_filter()
    refs = sorted(scan_referenced())
    # 目录引用（无扩展名）与导入资源都会被 all_resources 带走，不算缺失
    missing = [r for r in refs
               if "." in os.path.basename(r) and not matches(r, pats)]
    absent_on_disk = [r for r in refs if not os.path.exists(os.path.join(GAME, r))]

    print("导出预设 include_filter:", pats if pats else "（空）")
    print("脚本引用的 data 文件: %d 个" % len(refs))
    if absent_on_disk:
        print("本地缺失（没数据，改不了导出）:")
        for r in absent_on_disk:
            print("   ", r)
    if missing:
        print("!! 不会被导出（导出后运行时读不到）:")
        for r in missing:
            print("   ", r)
    else:
        print("全部会被导出 ✅")
    if a.strict and (missing or absent_on_disk):
        sys.exit(1)


if __name__ == "__main__":
    main()
