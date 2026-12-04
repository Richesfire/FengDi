# -*- coding: utf-8 -*-
"""把 IAS 仓库的最新动作系统同步进 game/action，并保证引擎侧改动只剩白名单。

用法：
    python tools/sync_action.py            # 同步（复制 + 改写 res:// 前缀 + 应用白名单补丁）
    python tools/sync_action.py --check    # 只检查：打印 game/action 与 IAS 的差异，不写文件
    python tools/sync_action.py --ias <路径>   # 指定 IAS 工程目录（默认读 FENGDI_IAS 或桌面路径）

为什么需要这个脚本：
    动作系统正本是 Desktop\\IAS（独立 git 仓库）。FengDi 里的 game/action 是它的副本，
    只允许存在**白名单**内的差异（越界保护之类）。以前靠手工复制，差一点就把补丁丢了。
"""
import argparse
import io
import os
import shutil
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ACTION = os.path.join(ROOT, "game", "action")
DEFAULT_IAS = os.path.join(os.path.expanduser("~"), "Desktop", "IAS", "godot", "IASv1.0")

# 复制范围（相对 IAS 工程根）
COPY_GLOBS = [
    ("scripts", ".gd"),
    ("scenes", ".tscn"),
    ("assets/models", ".glb"),
]

# res:// 前缀改写：IAS 的工程根 = FengDi 的 game/action
REWRITES = [
    ("res://materials/", "res://action/materials/"),
    ("res://scenes/", "res://action/scenes/"),
    ("res://scripts/", "res://action/scripts/"),
    ("res://shaders/", "res://action/shaders/"),
    ("res://assets/", "res://action/assets/"),
]

# 白名单补丁：同步后必须仍然存在；用 (文件, 原文, 替换) 描述
PATCHES = [
    ("scripts/player.gd",
     "\t\tif use_ride:\n\t\t\tvar ride_anim: StringName = RIDE_ATTACK_SWAP[state]",
     "\t\tif use_ride and RIDE_ATTACK_SWAP.has(state):\n"
     "\t\t\t# 表为空（IAS 原版也没有专用骑乘攻击动画）→ 复用地面动画；无此保护会越界\n"
     "\t\t\tvar ride_anim: StringName = RIDE_ATTACK_SWAP[state]"),
]


def ias_root(arg: str | None) -> str:
    p = arg or os.environ.get("FENGDI_IAS") or DEFAULT_IAS
    if not os.path.isdir(p):
        sys.exit("找不到 IAS 工程目录：%s（用 --ias 指定）" % p)
    return p


def list_files(ias: str):
    for rel_dir, ext in COPY_GLOBS:
        d = os.path.join(ias, rel_dir)
        if not os.path.isdir(d):
            continue
        for name in sorted(os.listdir(d)):
            if name.endswith(ext):
                yield os.path.join(rel_dir, name)


def sync(ias: str) -> None:
    n = 0
    for rel in list_files(ias):
        src = os.path.join(ias, rel)
        dst = os.path.join(ACTION, rel)
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        if rel.endswith((".gd", ".tscn")):
            text = io.open(src, encoding="utf-8").read()
            for a, b in REWRITES:
                text = text.replace(a, b)
            io.open(dst, "w", encoding="utf-8", newline="").write(text)
        else:
            shutil.copy2(src, dst)
        n += 1
    print("已复制 %d 个文件" % n)

    # 应用白名单补丁
    for rel, old, new in PATCHES:
        p = os.path.join(ACTION, rel)
        s = io.open(p, encoding="utf-8").read()
        if new in s:
            print("  补丁已存在:", rel)
            continue
        if old not in s:
            sys.exit("  !! 补丁落点找不到（IAS 改过这段？）：%s" % rel)
        s = s.replace(old, new)
        io.open(p, "w", encoding="utf-8", newline="").write(s)
        print("  已应用补丁:", rel)


def check(ias: str) -> int:
    """打印 game/action 与 IAS 的差异行数（应只剩白名单）。"""
    total = 0
    for rel in list_files(ias):
        a = os.path.join(ACTION, rel)
        b = os.path.join(ias, rel)
        if not os.path.exists(a):
            print("  缺失:", rel)
            total += 1
            continue
        if rel.endswith((".gd", ".tscn")):
            def norm(s: str) -> str:
                return s.lstrip("\ufeff").replace("\r\n", "\n")
            ta = norm(io.open(a, encoding="utf-8").read())
            tb = norm(io.open(b, encoding="utf-8").read())
            for x, y in REWRITES:
                tb = tb.replace(x, y)
            # IAS 的原始路径前缀也归一化（tscn 里可能带 action/ 前缀差异）

            # 白名单补丁在比较前归一化掉（否则每次 check 都会报有差异）
            for rel_p, old_p, new_p in PATCHES:
                if rel_p == rel.replace("\\", "/"):
                    ta = ta.replace(new_p, old_p)
            if rel.endswith(".tscn"):
                def strip_noise(s: str) -> str:
                    keep = []
                    for l in s.split("\n"):
                        if l.startswith("bones/") or "parent_id_path=" in l:
                            continue
                        keep.append(l)
                    return "\n".join(keep)
                ta, tb = strip_noise(ta), strip_noise(tb)
            if ta != tb:
                diff = sum(1 for l in ta.split("\n") if l not in tb.split("\n"))
                print("  有差异:", rel, "（%d 行）" % diff)
                total += 1
        else:
            if open(a, "rb").read() != open(b, "rb").read():
                print("  二进制不同:", rel)
                total += 1
    print("差异文件数:", total)
    return 0 if total == 0 else 1


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--ias")
    ap.add_argument("--check", action="store_true")
    a = ap.parse_args()
    ias = ias_root(a.ias)
    if a.check:
        sys.exit(check(ias))
    sync(ias)
    print("---- 同步后自检 ----")
    check(ias)


if __name__ == "__main__":
    main()
