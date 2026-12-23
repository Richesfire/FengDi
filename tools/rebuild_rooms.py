"""从 model/城镇 的 02–04、06 号 Blender 母版导出室内。默认只预览，--apply 才更新游戏。"""
from __future__ import annotations

import argparse
import os
import shutil
import struct
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TARGET = ROOT / "game/assets/interiors"
SOURCES = {"tavern": "02_酒肆", "inn": "03_客舍", "court": "04_官署", "chamber": "06_客房"}


def build(src: Path, out: Path, rooms, apply: bool) -> None:
    blender = Path(os.environ.get("BLENDER_EXE") or shutil.which("blender") or
                   r"C:\Program Files (x86)\Steam\steamapps\common\Blender\blender.exe")
    if not blender.is_file():
        raise FileNotFoundError("请用 BLENDER_EXE 指定 Blender 可执行文件")
    args = [blender, "-b", "-t", "5", "--factory-startup", "--disable-autoexec", "--python-exit-code", "7",
            "--python", ROOT / "tools/export_rooms.py", "--"]
    targets = {}
    for key in rooms:
        source = src / "城镇" / (SOURCES[key]+".blend")
        if not source.is_file():
            raise FileNotFoundError(source)
        target = TARGET / (key+".glb")
        targets[target] = target.read_bytes() if target.exists() else None
        args.extend([source, out / target.name, key])
    p = subprocess.run(args, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=300,
                       creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
    report = p.stdout.decode("utf8", "replace")
    for msg in report.splitlines():
        if msg.startswith("ROOM OK"):
            print(msg, flush=True)
    if p.returncode or any(f"ROOM OK {k} " not in report for k in rooms):
        raise RuntimeError("室内模型导出失败，未写入游戏\n"+report[-2400:])
    for target in targets:
        blob = (out / target.name).read_bytes()
        if len(blob) < 1024 or struct.unpack("<4sII", blob[:12]) != (b"glTF", 2, len(blob)):
            raise ValueError(f"模型不完整 {target.name}")
    print("预览目录", out)
    if not apply:
        return
    TARGET.mkdir(parents=True, exist_ok=True)
    replaced = []
    try:
        for target, old in targets.items():
            if (target.read_bytes() if target.exists() else None) != old:
                raise RuntimeError(f"导出期间目标发生变化 {target}")
            if old is not None:
                (out / ("更新前_"+target.name)).write_bytes(old)
            with tempfile.NamedTemporaryFile(dir=TARGET, delete=False) as stage:
                stage.write((out / target.name).read_bytes())
            try:
                Path(stage.name).replace(target)
                replaced.append(target)
            finally:
                Path(stage.name).unlink(missing_ok=True)
    except Exception:
        for target in reversed(replaced):
            old = targets[target]
            if old is None:
                target.unlink()
            else:
                target.write_bytes(old)
        raise
    print("已更新", "、".join(t.name for t in replaced))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--model", type=Path, default=ROOT.parent / "model")
    parser.add_argument("--room", choices=SOURCES)
    parser.add_argument("--apply", action="store_true")
    parser.add_argument("--output", type=Path)
    options = parser.parse_args()
    directory = options.output.resolve() if options.output else Path(tempfile.mkdtemp(prefix="FengDi-rooms-"))
    if options.output:
        directory.mkdir(parents=True, exist_ok=False)
    build(options.model.resolve(), directory, [options.room] if options.room else list(SOURCES), options.apply)
