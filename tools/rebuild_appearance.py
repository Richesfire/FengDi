"""从 19 号容貌或 20 号城中服饰母版重建游戏资源，默认仅生成预览，--apply 才会写回。"""
from __future__ import annotations

import argparse
import os
import shutil
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TARGET = ROOT / "game/assets/actors/ren_appearance.res"


def resolve(env, exe, default):
    path = Path(os.environ.get(env) or shutil.which(exe) or default)
    if not path.is_file():
        raise FileNotFoundError(f"未找到 {exe}，请设置 {env}")
    return str(path)


def build(model: Path, out: Path, apply: bool, costumes: bool = False):
    blender = resolve("BLENDER_EXE", "blender", r"C:\Program Files (x86)\Steam\steamapps\common\Blender\blender.exe")
    godot = resolve("GODOT_EXE", "godot", r"C:\Program Files (x86)\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe")
    family = "costumes" if costumes else "appearance"
    prefix = "COSTUME" if costumes else "APPEARANCE"
    target = TARGET.with_name("town_costumes.res") if costumes else TARGET
    source, = (model / ("装备/甲衣" if costumes else "人物")).glob("20_*.blend" if costumes else "19_*.blend")
    data = out / (family+".json")
    result = out / target.name
    steps = [
        ([blender, "-b", "-t", "5", "--factory-startup", "--disable-autoexec", "--python-exit-code", "7",
          "--python", ROOT / f"tools/export_{family}.py", "--", source, data], prefix+" SOURCE OK"),
        ([godot, "--headless", "--path", ROOT / "game", "--script", f"res://tools/bake_{family}.gd",
          "--", data, result], prefix+" BAKE OK"),
    ]
    previous = target.read_bytes() if target.exists() else None
    for args, marker in steps:
        p = subprocess.run(args, cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                           timeout=240, creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
        report = p.stdout.decode("utf8", "replace")
        print(report, flush=True)
        if p.returncode or marker not in report or "ERROR:" in report:
            raise RuntimeError("导出失败，保留现有游戏资源")
    if result.stat().st_size < 1024:
        raise ValueError("角色资源不完整")
    if apply:
        if (target.read_bytes() if target.exists() else None) != previous:
            raise RuntimeError("导出期间目标发生更改，已保留预览")
        if previous is not None:
            (out / "更新前.res").write_bytes(previous)
        with tempfile.NamedTemporaryFile(dir=target.parent, delete=False) as tmp:
            tmp.write(result.read_bytes())
        Path(tmp.name).replace(target)
        print("已更新", target)
    print("预览目录", out)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--model", type=Path, default=ROOT.parent / "model")
    parser.add_argument("--apply", action="store_true")
    parser.add_argument("--costumes", action="store_true", help="只重建 20 号城中服饰库")
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    directory = args.output.resolve() if args.output else Path(tempfile.mkdtemp(prefix="FengDi-appearance-"))
    if args.output:
        directory.mkdir(parents=True, exist_ok=False)
    build(args.model.resolve(), directory, args.apply, args.costumes)
