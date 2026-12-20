"""将 IAS 18 号和木弩独立导出到预览文件夹。仅 --apply 会更新游戏中的四件运行资源。"""
from argparse import ArgumentParser
from datetime import datetime
from pathlib import Path
from tempfile import TemporaryDirectory
import json
import os
import shutil
import subprocess
import sys

from verify import godot_exe, _environment

ROOT = Path(__file__).resolve().parents[1]
GAME = ROOT / "game"
MOTION = "action/animations/ias_combat.res"
FRAME = "action/animations/fd_crossbow_frame.res"
MODEL = "assets/carry/w_crossbow_t1.res"
ICON = "assets/carry/icons/w_crossbow_t1.res"
FILES = (MOTION, FRAME, MODEL, ICON)
EXPECTED = {"fd_kick", "fd_bash", "fd_brace", "fd_couch", "fd_crouch"} | {
    "fd_crossbow_" + name for name in ("idle_weapon", "reload", "ready", "hold", "release", "cancel", "recover")
}


def blender_exe():
    names = [os.environ.get("BLENDER_EXE"), "blender",
             r"C:\Program Files (x86)\Steam\steamapps\common\Blender\blender.exe"]
    names += sorted(Path(r"C:\Program Files\Blender Foundation").glob("Blender */blender.exe"), reverse=True)
    for name in names:
        if name and shutil.which(str(name)):
            return shutil.which(str(name))
    raise FileNotFoundError("找不到 Blender。请设置 BLENDER_EXE 指向 blender.exe。")


def run(args, env, log, expect=""):
    result = subprocess.run([str(x) for x in args], stdin=subprocess.DEVNULL, env=env,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, encoding="utf-8", errors="replace",
                            timeout=480, creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
    with log.open("a", encoding="utf-8") as stream:
        stream.write(result.stdout + "\n")
    if result.returncode or "SCRIPT ERROR:" in result.stdout or "ERROR:" in result.stdout or expect not in result.stdout:
        raise ValueError(f"构建中止，请看 {log}\n{result.stdout[-850:]}")


def sample(blender, src, dst, env, log):
    print(f"采样 {src.name}", flush=True)
    run([blender, "-b", "--factory-startup", "--disable-autoexec", "--python-exit-code", "7",
         "--python", ROOT / "tools/export_combat.py", "--", src, dst], env, log)
    return json.loads(dst.read_text(encoding="utf-8"))


def build(model, out):
    blender, godot = blender_exe(), godot_exe()
    source = model / "动作/IAS/18_步战与弩.blend"
    bow = model / "装备/兵器/14_兵器_木弩.blend"
    for f in (source, bow):
        if not f.is_file():
            raise FileNotFoundError(f"缺少源文件 {f}")
    out.mkdir(parents=True, exist_ok=False)
    log = out / "构建记录.txt"
    with TemporaryDirectory(prefix="fengdi-combat-") as staging:
        folder = Path(staging)
        env = _environment(folder)
        scene = folder / "game"
        scene.mkdir()
        (scene / "project.godot").write_text(
            'config_version=5\n[application]\nconfig/name="FengDiBake"\n[display]\nwindow/size/viewport_width=640\n'
            'window/size/viewport_height=360\n',
            encoding="utf-8")
        # 隔离导入只需要基础人物与原动作库，既不复制大地图，也不打开游戏存档。
        for rel in ["tools/bake_combat.gd", "tools/bake_refined.gd", "tools/bake_weapon_icon.gd",
                    "action/assets/models/character.glb", "action/animations/ias_single.res",
                    "action/animations/ias_extra.res", "action/animations/ias_pole.res"]:
            dst = scene / rel
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(GAME / rel, dst)
        pose = sample(blender, source, folder / "motion.json", env, log)
        if not EXPECTED.issubset(pose["clips"]):
            raise ValueError("缺少动作 " + "、".join(sorted(EXPECTED.difference(pose["clips"]))))
        if len(pose["bones"]) != 20 or len(set(pose["bones"])) != 20 or pose["fps"] != 24:
            raise ValueError("预期为 20 根主骨，24 帧每秒")
        geometry = sample(blender, bow, folder / "model.json", env, log)
        if len(geometry["mesh"]["triangles"]) <= len(geometry["unstrung"]["triangles"]):
            raise ValueError("未找到独立弩弦。弦物件名称应以“弩弦”开头。")
        engine = [godot, "--headless", "--path", scene]
        run(engine + ["--import"], env, log, "Godot Engine")
        for name in ["motion", "model"]:
            run(engine + ["--script", "res://tools/bake_combat.gd", "--", folder / (name + ".json"), folder],
                env, log, "错误 0")
        for rel in (MOTION, FRAME, MODEL):
            (out / rel).parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(folder / Path(rel).name, out / rel)
        (scene / MODEL).parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(out / MODEL, scene / MODEL)
        (out / ICON).parent.mkdir(parents=True, exist_ok=True)
        # 图标与正式工程使用同一渲染器。强制兼容模式会改变漆面、弦和边缘的亮度。
        run([godot, "--path", scene, "--windowed", "--audio-driver", "Dummy", "--script",
             "res://tools/bake_weapon_icon.gd", "--", "w_crossbow_t1", (out / ICON).parent], env, log, "[兵器图标]")
        if not all((out / f).is_file() and (out / f).stat().st_size > 100 for f in FILES):
            raise ValueError("未得到完整的四项产物")
        report = {"动作": pose["sha256"], "木弩": geometry["sha256"],
                  "帧数": {k: len(v) for k, v in pose["clips"].items()},
                  "顶点": len(geometry["mesh"]["vertices"]), "三角面": len(geometry["mesh"]["triangles"])}
        (out / "来源与帧数.json").write_text(json.dumps(report, indent=2, ensure_ascii=False), encoding="utf-8")
        print(f"完成 {len(pose['clips'])} 段动作、木弩、无弦弩身和物品图标。预览位于 {out}")


def install(out, game):
    backup = out / "更新前"
    changed = []
    for rel in FILES:
        target = game / rel
        if target.is_file():
            (backup / rel).parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(target, backup / rel)
    try:
        for rel in FILES:
            target = game / rel
            target.parent.mkdir(parents=True, exist_ok=True)
            pending = target.with_suffix(".res.new")
            with pending.open("xb") as dst:
                dst.write((out / rel).read_bytes())
            pending.replace(target)
            changed.append(rel)
    except OSError:
        for rel in changed:
            previous = backup / rel
            if previous.is_file():
                shutil.copyfile(previous, game / rel)
            else:
                (game / rel).unlink(missing_ok=True)
        raise
    print(f"已更新四件运行资源。原件位于 {backup}")


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("--model", type=Path, default=ROOT.parent / "model", help="可编辑美术源仓库")
    parser.add_argument("--output", type=Path, help="新的预览文件夹，须位于两个仓库之外")
    parser.add_argument("--apply", action="store_true", help="全部构建成功后备份并更新四件运行资源")
    args = parser.parse_args()
    model = args.model.resolve()
    out = (args.output or ROOT.parent / "FengDi_资料库/动作预览" / datetime.now().strftime("%Y%m%d-%H%M%S")).resolve()
    if any(base == out or base in out.parents for base in (ROOT, model)):
        parser.error("请把预览输出放到游戏、美术源两个目录之外")
    try:
        build(model, out)
        if args.apply:
            install(out, GAME)
        else:
            print("仅导出预览。要更新游戏，请添加 --apply。")
    except (OSError, ValueError, subprocess.TimeoutExpired) as exc:
        print(exc, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
