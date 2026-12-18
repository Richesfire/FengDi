"""把游戏外置数据复制到导出目录，默认读取 Godot 第一个预设的导出路径。

python tools/prepare_dist.py --dry-run
python tools/prepare_dist.py --dst <发布目录>
"""
import argparse
import os
from pathlib import Path
import re
import shutil
import sys
import tempfile

if __package__:
    from .check_export_data import GAME, build_plan, excluded, report
else:
    from check_export_data import GAME, build_plan, excluded, report


def export_path(game: Path) -> Path:
    preset = (game / "export_presets.cfg").read_text(encoding="utf-8-sig")
    match = re.search(r'^export_path="(.+)"', preset, re.M)
    if match:
        return (game / match[1]).resolve()
    return game.parents[1] / "FengDi_发布" / "dist" / "锋镝" / "锋镝.exe"


def _preflight(game: Path, out: Path, plan) -> None:
    src = (game / "data").resolve()
    target = out.resolve()
    if src == target or src in target.parents or target in src.parents:
        raise ValueError("发布 data 目录不能与源数据目录重叠")
    # 旧版全量复制过的目录可能残留原料。明确报错，避免静默把旧包发出去或自动删除用户文件。
    for path in out.rglob("*"):
        rel = path.relative_to(out).as_posix()
        if excluded(rel):
            raise ValueError(f"目标有上次遗留的开发文件 {rel}，请用 --dst 指定干净的发布目录")
    for rel in plan.files:
        path = out / rel
        if target not in path.resolve().parents or path.is_symlink() or (path.exists() and not path.is_file()):
            raise ValueError("目标不是发布目录中的普通文件 " + rel)


def prepare(game: Path, dst: Path, dry_run=False) -> int:
    plan = build_plan(game)
    report(plan)
    if plan.errors:
        return 1
    out = dst / "data"
    print("目标目录", out)
    if dry_run:
        return 0
    _preflight(game, out, plan)
    copied = 0
    for rel, source in plan.files.items():
        target = out / rel
        if plan.matches(rel, target):
            continue
        target.parent.mkdir(parents=True, exist_ok=True)
        # 同目录写临时文件，拷贝中断也不会把旧文件截断。
        with tempfile.NamedTemporaryFile(dir=target.parent, prefix=".fengdi-", suffix=".tmp", delete=False) as tmp:
            pending = Path(tmp.name)
        try:
            if rel in plan.replacements:
                pending.write_bytes(plan.replacements[rel])
            else:
                shutil.copy2(source, pending)
            if not plan.matches(rel, pending):
                raise ValueError(f"复制后校验失败，保留原目标文件 {rel}")
            os.replace(pending, target)
        finally:
            pending.unlink(missing_ok=True)
        copied += 1
    print(f"写入 {copied} 个，未变 {len(plan.files)-copied} 个。发布数据逐项核验通过。")
    exe = dst / export_path(game).name
    if exe.is_file():
        print(f"游戏程序与外置数据共 {exe.stat().st_size + sum(plan.size(rel) for rel in plan.files):,} 字节。")
    else:
        print("当前只准备了外置数据，游戏程序仍需从 Godot 导出。")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dst", type=Path, help="发布目录，数据将写入其下的 data 目录")
    parser.add_argument("--dry-run", action="store_true", help="只列出复制计划和源数据检查结果")
    args = parser.parse_args()
    try:
        return prepare(GAME, (args.dst or export_path(GAME).parent).resolve(), args.dry_run)
    except (OSError, ValueError) as exc:
        print("[错误]", exc, file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
