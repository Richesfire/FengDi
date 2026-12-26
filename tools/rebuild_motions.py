"""一键从可编辑源重建锋镝动作。仅用 Python 标准库，默认只预览，全数合格后可选安装。"""
from argparse import ArgumentParser
from datetime import datetime
from pathlib import Path
from tempfile import TemporaryDirectory, NamedTemporaryFile
import hashlib
import re
import json
import os
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
GAME = ROOT / "game"
IAS = ("05", "06", "07", "08", "14", "15", "16", "17", "18")
CLIPS = {"refined": 54, "single": 48, "extra": 43, "pole": 23, "polearm": 41, "lance": 23}
COMMON = ("action/assets/models/character.glb",
          *(f"action/animations/ias_{k}.res" for k in (*CLIPS, "combat")),
          "action/animations/switch_shield.res", "assets/actors/ren_study.scn",
          "assets/actors/ren_hands.res", "assets/carry/w_polearm_t1.res", "assets/carry/w_lance_t1.res")
COSTUME = ("assets/actors/ren_outfit.res", "assets/actors/armor_icons.res", "assets/actors/ma_barding.res")
EXPECTED_COMBAT = {"fd_kick", "fd_bash", "fd_brace", "fd_couch", "fd_crouch"} | {
    "fd_crossbow_" + k for k in ("idle_weapon", "reload", "ready", "hold", "release", "cancel", "recover")
}
IDENTITY = "锋镝动作包-v2"


def sha(path):
    if not path.exists():
        return None
    with path.open("rb") as file:
        h = hashlib.sha256()
        for data in iter(lambda: file.read(1024 * 1024), b""):
            h.update(data)
        return h.hexdigest()


def write_json(path, doc):
    path.write_text(json.dumps(doc, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def copy(src, dest):
    dest.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(src, dest)


def which_tool(key, names, paths):
    if os.getenv(key):
        custom = Path(os.environ[key].strip('"')).expanduser()
        if not custom.is_file():
            raise FileNotFoundError(f"{key} 指向的文件不存在 {custom}")
        return custom.resolve()
    for candidate in names:
        hit = shutil.which(candidate)
        if hit:
            return Path(hit).resolve()
    for candidate in paths:
        if candidate.is_file():
            return candidate.resolve()
    raise FileNotFoundError(f"找不到 {key}。请在启动设置里填写可执行文件的完整路径。")


def tools():
    prog = Path(os.environ.get("ProgramFiles", "C:/Program Files"))
    prog32 = Path(os.environ.get("ProgramFiles(x86)", "C:/Program Files (x86)"))
    steam = prog32 / "Steam/steamapps/common"
    bl = which_tool("BLENDER_EXE", ("blender",), [
        steam / "Blender/blender.exe",
        *sorted((prog / "Blender Foundation").glob("Blender */blender.exe"), reverse=True)])
    gd = which_tool("GODOT_EXE", ("godot4", "godot"), [
        steam / "Godot Engine/godot.windows.opt.tools.64.exe",
        *sorted((ROOT / "tools").glob("Godot_v4*win64.exe"), reverse=True)])
    return bl, gd


def clean_env(folder):
    env = os.environ.copy()
    for name, key in (("roaming", "APPDATA"), ("local", "LOCALAPPDATA"), ("temp", "TEMP"),
                      ("data", "XDG_DATA_HOME"), ("config", "XDG_CONFIG_HOME"), ("cache", "XDG_CACHE_HOME")):
        (folder / name).mkdir()
        env[key] = str(folder / name)
    env["TMP"] = env["TEMP"]
    env["PYTHONUTF8"] = "1"
    for key in ("PYTHONPATH", "PYTHONHOME", "BLENDER_USER_SCRIPTS", "BLENDER_USER_CONFIG"):
        env.pop(key, None)
    return env


def run(args, env, log, expected="", timeout=720):
    # 后台制作图标时也不抢占正在编辑的 Blender 窗口。
    opts = {}
    if os.name == "nt":
        start = subprocess.STARTUPINFO()
        start.dwFlags = subprocess.STARTF_USESHOWWINDOW
        start.wShowWindow = subprocess.SW_HIDE
        opts.update(startupinfo=start, creationflags=subprocess.CREATE_NO_WINDOW)
    p = subprocess.run([str(x) for x in args], cwd=log.parent, env=env, stdin=subprocess.DEVNULL,
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=timeout, **opts)
    text = p.stdout.decode("utf8", errors="replace")
    with log.open("a", encoding="utf8") as f:
        f.write("\n" + " ".join(str(x) for x in args) + "\n" + text + "\n")
    if p.returncode or any(x in text for x in ("Traceback", "SCRIPT ERROR:", "Parse Error", "ERROR:", " | ERROR ")) or expected not in text:
        raise RuntimeError(f"制作失败，详见 {log}\n{text[-950:]}")
    return text


def one(root, pattern):
    paths = list(root.glob(pattern + "_*.blend"))
    if len(paths) != 1 or not paths[0].is_file():
        raise ValueError(f"{root} 中应有且仅有一份 {pattern}_*.blend，请将备份存到其他目录")
    return paths[0]


def sources(model, full):
    src = {i: one(model / "动作/IAS", i) for i in IAS}
    src["人物"] = one(model / "人物", "09")
    if full:
        src["甲衣"] = one(model / "装备/甲衣", "12")
        src["马甲"] = one(model / "坐骑", "12")
    return src


def read_poses(stage):
    pose = json.loads((stage / "refined.json").read_text("utf8"))
    combat = json.loads((stage / "combat.json").read_text("utf8"))
    hands = json.loads((stage / "hands.json").read_text("utf8"))
    if {k: len(v) for k, v in pose["libraries"].items()} != CLIPS or set(combat["clips"]) != EXPECTED_COMBAT:
        raise ValueError("动作组不完整，请保留各文件中的正式动作名")
    if (combat["bones"] != pose["bones"] or len(pose["bones"]) != 20 or len(set(pose["bones"])) != 20
            or len(hands["bones"]) != 30 or len(set(hands["bones"])) != 30):
        raise ValueError("身体或分指骨架不一致")
    if any(value != 24 for value in (pose["fps"], combat["fps"], hands["rate"])):
        raise ValueError("动作需要保持 24 帧/秒")
    if set(pose["bones"]) & set(hands["bones"]):
        raise ValueError("身体或分指骨架不一致")
    clips = {k: len(v) for group in [*pose["libraries"].values(), combat["clips"]] for k, v in group.items()}
    clips["switch_shield"] = len(json.loads((stage / "shield.json").read_text("utf8"))["frames"])
    if len(clips) != 245 or not all(clips.values()) or {k: v["n"] for k, v in hands["clips"].items()} != clips:
        raise ValueError("分指与动作的名称或帧长不一致，检查重名、漏键和另存的动作")
    return {"动作数": len(clips), "动作帧数": clips, "挂点": pose["sockets"]}


def build(model, output, full):
    model, output = model.resolve(), output.resolve()
    if any(output == p or p in output.parents for p in (ROOT, model)):
        raise ValueError("输出目录应在游戏和美术源目录之外")
    src = sources(model, full)
    tools_bl, tools_gd = tools()
    products = COMMON + (COSTUME if full else ())
    hashes = {str(f.relative_to(model).as_posix()): sha(f) for f in src.values()}
    previous = {rel: sha(GAME / rel) for rel in products}
    output.mkdir(parents=True, exist_ok=False)
    log = output / "构建记录.txt"
    print(f"从 {model} 读取动作，记录在 {log}", flush=True)
    with TemporaryDirectory(prefix="FengDi-") as td:
        stage = Path(td)
        env = clean_env(stage)
        mini = stage / "game"
        mini.mkdir()
        (mini / "project.godot").write_text('config_version=5\n[application]\nconfig/name="FengDiRigBake"\n', encoding="utf8")
        for script in ("refined", "combat", "shield", "figure", "check") + (("tailor", "armor_icons", "barding") if full else ()):
            rel = f"tools/bake_{script}.gd"
            copy(GAME / rel, mini / rel)
        for key in ("single", "extra", "pole"):
            rel = f"action/animations/ias_{key}.res"
            copy(GAME / rel, mini / rel)
        if full:
            rel = "action/assets/models/horse.glb"
            copy(GAME / rel, mini / rel)

        def export(name, *args):
            print("采样", name, flush=True)
            run([tools_bl, "-b", "--factory-startup", "--disable-autoexec", "--python-exit-code", "7",
                 "-P", ROOT / "tools" / f"export_{name}.py", "--", *args], env, log)

        def bake(name, marker, *args, display=False):
            print("生成", name, flush=True)
            mode = ["--windowed", "--resolution", "800x600", "--audio-driver", "Dummy"] if display else ["--headless"]
            run([tools_gd, *mode, "--path", mini, "--script", f"res://tools/bake_{name}.gd", "--", *args],
                env, log, marker)

        ia = src["05"].parent
        export("refined", ia, stage / "refined.json")
        export("combat", src["18"], stage / "combat.json")
        export("shield", src["14"], stage / "shield.json")
        export("hands", ia, stage / "hands.json")
        report = read_poses(stage)
        export("actors", model, stage, "--character-only")
        copy(stage / "character.glb", mini / COMMON[0])
        if full:
            export("tailor", src["甲衣"], stage / "outfit.glb")
            export("barding", src["马甲"], stage / "barding.glb")
        run([tools_gd, "--headless", "--path", mini, "--import"], env, log, "Godot Engine v4.")
        bake("refined", "[动作] 检查失败 0", stage / "refined.json", stage)
        bake("shield", "[盾] switch_shield", stage / "shield.json", stage / "switch_shield.res")
        bake("combat", "ias_combat.res 错误 0", stage / "combat.json", stage)
        bake("figure", "错误 0", stage / "FD_Ren_50_LOD0.glb", stage / "hands.json", stage)
        if full:
            bake("tailor", "错误 0", stage / "outfit.glb", stage)
            bake("barding", "[马甲] 错误 0", stage / "barding.glb", stage)
            bake("armor_icons", "[衣甲图标] 207 件；写入 0", stage / "ren_outfit.res", stage, GAME / "assets/attire/qin", display=True)
        bake("check", "[回读] PASS 245", stage)
        files = {}
        for rel in products:
            path = stage / Path(rel).name
            if not path.is_file() or path.stat().st_size < 100:
                raise RuntimeError("产物无效 " + rel)
            dest = output / "game" / rel
            copy(path, dest)
            files[rel] = sha(dest)
        if any(sha(model / rel) != h for rel, h in hashes.items()):
            raise RuntimeError("导出期间源文件发生变化，未应用，请保存后重新生成")
        write_json(output / "动作与挂点.json", report)
        manifest = {"format": IDENTITY, "full": full, "source": hashes, "files": files, "prior": previous}
        write_json(output / "manifest.json", manifest)
    print(f"回读通过，245 段，{len(products)} 个游戏资源。", flush=True)
    return manifest


def atomic_copy(source, dest):
    dest.parent.mkdir(parents=True, exist_ok=True)
    with NamedTemporaryFile(prefix=".fd-", suffix=".tmp", dir=dest.parent, delete=False) as stream:
        temp = Path(stream.name)
    try:
        shutil.copyfile(source, temp)
        temp.replace(dest)
    finally:
        temp.unlink(missing_ok=True)


def replace_files(assets, backup, new, prior):
    """安装清单仅允许固定相对路径。失败时按逆序复原已经成功的文件。"""
    changed = [k for k, h in new.items() if prior[k] != h]
    for rel in new:
        if sha(GAME / rel) != prior[rel]:
            raise ValueError("游戏文件在制作后已变化，保留该文件并停止 " + rel)
        if rel in changed and new[rel] is not None and sha(assets / rel) != new[rel]:
            raise ValueError("产物校验不通过 " + rel)
    backup.mkdir(parents=True, exist_ok=False)
    for rel in changed:
        if prior[rel] is not None:
            copy(GAME / rel, backup / rel)
            if sha(backup / rel) != prior[rel]:
                raise IOError("备份校验不通过 " + rel)
    done = []
    try:
        for rel in changed:
            target = GAME / rel
            if sha(target) != prior[rel]:
                raise ValueError(f"{rel} 正在被其他程序修改")
            if new[rel] is None:
                target.unlink()
            else:
                atomic_copy(assets / rel, target)
            done.append(rel)
            if sha(target) != new[rel]:
                raise IOError("写入校验失败 " + rel)
    except BaseException:
        errors = []
        for rel in reversed(done):
            try:
                if prior[rel] is None:
                    (GAME / rel).unlink(missing_ok=True)
                else:
                    atomic_copy(backup / rel, GAME / rel)
            except OSError as err:
                errors.append(str(err))
        if errors:
            raise RuntimeError(f"部分文件被占用，原件保存在 {backup}，请关闭游戏后恢复。{errors}")
        raise
    return len(changed)


def install(folder, manifest, restore=False):
    if not isinstance(manifest, dict) or not isinstance(manifest.get("full"), bool):
        raise ValueError("不是可恢复的动作构建记录")
    allowed = COMMON + (COSTUME if manifest["full"] else ())
    if manifest.get("format") != IDENTITY or any(
            not isinstance(manifest.get(k), dict) or set(manifest[k]) != set(allowed) for k in ("prior", "files")):
        raise ValueError("动作包版本或路径不符")
    new, prior = manifest["files"], manifest["prior"]
    hashes = [*new.values(), *(v for v in prior.values() if v is not None)]
    if not all(isinstance(v, str) and re.fullmatch(r"[a-f0-9]{64}", v) for v in hashes):
        raise ValueError("动作校验码缺失或格式无效")
    for rel in allowed:
        if not (GAME / rel).resolve().is_relative_to(GAME.resolve()):
            raise ValueError("游戏资源链接指向目录外 " + rel)
    assets = folder / "game"
    backup = folder / "更新前"
    if restore:
        assets, backup = backup, folder / "恢复前"
        new, prior = prior, new
    count = replace_files(assets, backup, new, prior)
    print(f"已{'恢复' if restore else '更新'} {count} 项，备份位于 {backup}")


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("--model", type=Path, default=ROOT.parent / "model")
    parser.add_argument("--output", type=Path, default=ROOT.parent / "FengDi_资料库/动作预览" /
                        datetime.now().strftime("%Y%m%d-%H%M%S-%f"))
    parser.add_argument("--full", action="store_true", help="同时重建 12 号人甲、马甲和人甲图标，需图形设备")
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--apply", action="store_true", help="全部回读通过后安装到相邻游戏")
    group.add_argument("--restore", type=Path, help="指定一次完整的导出目录，恢复安装前文件")
    args = parser.parse_args()
    try:
        if args.restore:
            folder = args.restore.resolve()
            data = json.loads((folder / "manifest.json").read_text("utf8"))
            install(folder, data, True)
        else:
            output = args.output.resolve()
            manifest = build(args.model, output, args.full)
            if args.apply:
                install(output, manifest)
            else:
                print("预览完成，游戏和源文件均未改动。")
    except (OSError, RuntimeError, ValueError, KeyError, TypeError, subprocess.TimeoutExpired) as exc:
        print(exc, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
