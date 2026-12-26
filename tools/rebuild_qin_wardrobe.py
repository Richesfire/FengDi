"""从 21 号秦地衣甲重建逐件网格和整套人马甲图标。默认仅生成预览。"""
from argparse import ArgumentParser
from datetime import datetime
from pathlib import Path
from tempfile import TemporaryDirectory
import json
import re
import subprocess
import sys

from rebuild_motions import GAME, ROOT, clean_env, copy, one, replace_files, run, sha, tools, write_json

ATTIRE = "assets/attire/qin"
ICONS = "assets/actors/armor_icons.res"
BASE = ("action/assets/models/character.glb", "assets/actors/ren_outfit.res", "assets/actors/ma_barding.res")
TABLE = "data/generated/equipment.json"
FORMAT = "锋镝秦地衣甲-v1"


def listed():
    rows = json.loads((GAME / TABLE).read_text("utf8"))["items"]
    ids = [row["id"] for row in rows if row.get("kind") == "armor" and row["id"].startswith("qin_")
           and not re.search(r"_t[1-6]$", row["id"])]
    if len(ids) != 168 or len(set(ids)) != len(ids) or not all(
            re.fullmatch(r"qin_(helm|body|shoulder|arm|boot|cloth)_[a-z][a-z0-9_]*", key) for key in ids):
        raise ValueError("应从装备表读到 168 件有独立编号的秦地衣甲")
    names = sorted(ids + [key + "_skirt" for key in ids if key.startswith("qin_body_")])
    if len(set(names)) != 210:
        raise ValueError("需要 168 件实物和 42 份独立下摆")
    return set(ids), [f"{ATTIRE}/{key}.res" for key in names] + [ICONS]


def build(model, output):
    if any(output == p or p in output.parents for p in (ROOT, model)):
        raise ValueError("请选择游戏和美术源目录之外的新目录")
    source = one(model / "装备/甲衣", "21")
    blender, godot = tools()
    ids, products = listed()
    initial = {rel: sha(GAME / rel) for rel in products}
    inputs = {rel: sha(GAME / rel) for rel in (*BASE, TABLE)}
    source_hash = sha(source)
    output.mkdir(parents=True, exist_ok=False)
    log = output / "构建记录.txt"
    print("读取", source, "，记录在", log, flush=True)
    with TemporaryDirectory(prefix="FengDi-Qin-") as folder:
        stage = Path(folder)
        env = clean_env(stage)
        mini = stage / "game"
        mini.mkdir()
        (mini / "project.godot").write_text('config_version=5\n[application]\nconfig/name="FengDiQinBake"\n', "utf8")
        copy(GAME / BASE[0], mini / BASE[0])
        copy(GAME / BASE[2], stage / "ma_barding.res")
        for script in ("bake_tailor", "bake_qin_wardrobe", "bake_armor_icons"):
            rel = f"tools/{script}.gd"
            copy(GAME / rel, mini / rel)
        glb = stage / "wardrobe.glb"
        run([blender, "-b", "--factory-startup", "--disable-autoexec", "--python-exit-code", "7",
             "-P", ROOT / "tools/export_qin_wardrobe.py", "--", source, glb], env, log, "[秦地衣甲] 导出 168 件")
        if set(json.loads(glb.with_suffix(".json").read_text("utf8"))) != ids:
            raise ValueError("正本中的衣甲编号与装备表不一致")
        run([godot, "--headless", "--path", mini, "--import"], env, log, "Godot Engine v4.")
        attire = output / "game" / ATTIRE
        run([godot, "--headless", "--path", mini, "--script", "res://tools/bake_qin_wardrobe.gd", "--", glb, attire],
            env, log, "[秦地衣甲] 168 件，210 网格，错误 0")
        if {p.name for p in attire.glob("*.res")} != {Path(rel).name for rel in products[:-1]}:
            raise ValueError("产物与装备表的分件列表不一致")
        run([godot, "--windowed", "--resolution", "800x600", "--audio-driver", "Dummy", "--path", mini,
             "--script", "res://tools/bake_armor_icons.gd", "--", GAME / BASE[1], stage, attire],
            env, log, "[衣甲图标] 207 件；写入 0")
        copy(stage / "armor_icons.res", output / "game" / ICONS)
        copy(stage / "armor_icons.png", output / "衣甲图标.png")
        if source_hash != sha(source) or any(sha(GAME / rel) != digest for rel, digest in inputs.items()):
            raise ValueError("导出期间正本、角色、图集、马甲或装备表发生变化，请保存后重建")
        files = {rel: sha(output / "game" / rel) for rel in products}
        report = {"format": FORMAT, "source": {source.name: source_hash}, "inputs": inputs,
                  "files": files, "prior": initial}
        write_json(output / "manifest.json", report)
        print("已从正本重建 210 份网格和 207 枚人马甲图标。")
        return report


def install(folder, report, restore=False):
    _, products = listed()
    if report.get("format") != FORMAT or any(set(report[key]) != set(products) for key in ("files", "prior")):
        raise ValueError("清单或资源路径不符")
    if report["inputs"] != {rel: sha(GAME / rel) for rel in (*BASE, TABLE)}:
        raise ValueError("当前角色、装备表或图集与构建时不同，请先核对对应版本")
    for rel in products:
        if not (GAME / rel).resolve().is_relative_to(GAME.resolve()):
            raise ValueError("游戏资源指向目录外 " + rel)
    new, old = report["files"], report["prior"]
    if not all(isinstance(h, str) and re.fullmatch("[a-f0-9]{64}", h) for h in
               [*new.values(), *(h for h in old.values() if h is not None)]):
        raise ValueError("无效的文件校验值")
    assets, backup = folder / "game", folder / "更新前"
    if restore:
        assets, backup, new, old = backup, folder / "恢复前", old, new
    count = replace_files(assets, backup, new, old)
    print("已恢复" if restore else "已安装", count, "项，备份位于", backup)


def main():
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("--model", type=Path, default=ROOT.parent / "model")
    parser.add_argument("--output", type=Path, default=ROOT.parent / "FengDi_资料库/秦地衣甲预览" /
                        datetime.now().strftime("%Y%m%d-%H%M%S-%f"))
    actions = parser.add_mutually_exclusive_group()
    actions.add_argument("--apply", action="store_true", help="重建后备份并安装网格和图标")
    actions.add_argument("--restore", type=Path, help="从指定构建目录恢复上次安装前的网格和图标")
    args = parser.parse_args()
    try:
        if args.restore:
            folder = args.restore.resolve()
            install(folder, json.loads((folder / "manifest.json").read_text("utf8")), True)
        else:
            folder = args.output.resolve()
            report = build(args.model.resolve(), folder)
            if args.apply:
                install(folder, report)
            else:
                print("仅生成预览，游戏和美术正本保持原样。")
    except (OSError, TypeError, ValueError, KeyError, RuntimeError, subprocess.TimeoutExpired) as exc:
        print(exc, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
