"""重烘 11 号栗马动作。默认在仓库外预览，--apply 校验备份后才安装。"""
import argparse
from datetime import datetime
import os
from pathlib import Path
import tempfile

from rebuild_motions import atomic_copy, clean_env, copy, one, run, sha, which_tool


ROOT = Path(__file__).resolve().parents[1]
HORSE = ROOT / "game/action/assets/models/horse.glb"


def install(files, prior, backup):
    changed = [(src, dst) for src, dst in files if sha(src) != prior[dst]]
    backup.mkdir(parents=True, exist_ok=False)
    for src, dst in changed:
        if not src.is_file() or not dst.is_file() or prior[dst] != sha(dst):
            raise ValueError(f"文件已变化或缺失，停止替换 {dst}")
        copy(dst, backup / dst.name)
        if sha(backup / dst.name) != prior[dst]:
            raise OSError(f"备份校验失败 {dst}")
    written = []
    try:
        for src, dst in changed:
            if sha(dst) != prior[dst]:
                raise ValueError(f"文件已变化，请重新制作 {dst}")
            atomic_copy(src, dst)
            written.append(dst)
            if sha(src) != sha(dst):
                raise OSError(f"安装校验失败 {dst}")
    except BaseException:
        for dst in reversed(written):
            atomic_copy(backup / dst.name, dst)
        raise
    return len(changed)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--model", type=Path, default=ROOT.parent / "model", help="美术源仓库")
    parser.add_argument("--output", type=Path, help="新的预览目录，默认在两个仓库外")
    parser.add_argument("--fit", action="store_true", help="同时重烘分件、马甲和马具中的试装动作")
    parser.add_argument("--apply", action="store_true", help="安装已重烘的文件，保留备份")
    args = parser.parse_args()
    model = args.model.resolve()
    folder = model / "坐骑"
    source = one(folder, "11")
    fit = [one(folder, "11a"), one(folder, "12"), folder / "马具_辔头与鞍垫.blend"] if args.fit else []
    stamp = datetime.now().strftime("%Y%m%d-%H%M%S-%f")
    out = (args.output or ROOT.parent / "FengDi_资料库" / "战马动作" / stamp).resolve()
    if any(out.is_relative_to(root) for root in (ROOT, model)):
        parser.error("请使用仓库外的新目录保存预览和备份")
    if not all(p.is_file() for p in [source, HORSE, *fit]):
        parser.error("找不到栗马、分档模板或试装源")
    prior = {p: sha(p) for p in (HORSE, source, *fit)}
    prog = Path(os.getenv("ProgramFiles", "C:/Program Files"))
    prog32 = Path(os.getenv("ProgramFiles(x86)", "C:/Program Files (x86)"))
    bl = which_tool("BLENDER_EXE", ("blender",), [
        prog32 / "Steam/steamapps/common/Blender/blender.exe",
        *sorted((prog / "Blender Foundation").glob("Blender */blender.exe"), reverse=True)])
    out.mkdir(parents=True, exist_ok=False)
    result = out / "horse.glb"
    with tempfile.TemporaryDirectory() as tmp:
        run([bl, "--factory-startup", "-b", source, "--disable-autoexec", "--python-exit-code", "1",
             "--python", Path(__file__).with_name("export_horse.py"), "--", "--template", HORSE,
             "--output", result, "--fit", *fit], clean_env(Path(tmp)), out / "bake.log", "HORSE_BAKE_OK")
    if prior[source] != sha(source):
        raise ValueError("制作期间动作正本已变化，请保存后再试")
    print("预览生成于", out)
    if args.apply:
        count = install([(result, HORSE)] + [(out / "fit" / p.name, p) for p in fit], prior, out / "before")
        print("已更新", count, "个文件，修改前的文件保存在", out / "before")


if __name__ == "__main__":
    main()
